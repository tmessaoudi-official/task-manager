import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../domain/pasted_text.dart';
import '../domain/quick_add.dart';
import 'format.dart';
import 'session.dart';

Future<void> showQuickAdd(BuildContext context, Session session) {
  ScaffoldMessenger.of(context).clearSnackBars();
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => QuickAdd(session: session),
  );
}

/// The words that quick-add has read stand out inside the field (CAP-011).
class _HighlightedText extends TextEditingController {
  _HighlightedText(this.session) : super(text: session.unsaved);

  final Session session;

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final colors = Theme.of(context).colorScheme;
    final marked = TextStyle(
      color: colors.onPrimaryContainer,
      backgroundColor: colors.primaryContainer,
      fontWeight: FontWeight.w600,
    );
    final spans = <TextSpan>[];
    var at = 0;
    for (final token in session.parse(text).tokens) {
      if (token.start < at) continue;
      spans
        ..add(TextSpan(text: text.substring(at, token.start)))
        ..add(TextSpan(text: text.substring(token.start, token.end), style: marked));
      at = token.end;
    }
    return TextSpan(
      style: style,
      children: [
        ...spans,
        TextSpan(text: text.substring(at)),
      ],
    );
  }
}

/// Quick-add with its preview (CAP-010 to CAP-012, CAP-014). It stays open, so that several items follow each other.
class QuickAdd extends StatefulWidget {
  const QuickAdd({super.key, required this.session});

  final Session session;

  @override
  State<QuickAdd> createState() => _QuickAddState();
}

class _QuickAddState extends State<QuickAdd> {
  late final _text = _HighlightedText(widget.session)..addListener(_onText);
  final _focus = FocusNode();
  var _saved = false, _refused = false;

  /// What the Undo beside "Saved" takes back.
  int? _action;

  Session get _session => widget.session;

  void _onText() {
    if (_text.text == _session.unsaved) return;
    setState(() {
      _session.unsaved = _text.text;
      _saved = _saved && _text.text.isEmpty;
      _refused = false;
    });
  }

  void _save(List<Draft> drafts, {String body = ''}) {
    _session.capture(drafts, body: body);
    final saved = _session.didIt;
    if (saved) _text.clear();
    setState(() {
      _saved = saved;
      _refused = !saved;
      _action = _session.action;
    });
    _focus.requestFocus();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final format = Format(context, _session.days), strings = format.strings;
    final text = _text.text;
    final pasted = PastedText(text);
    final several = pasted.hasSeveralLines;
    final draft = _session.parse(several ? pasted.firstLine : text);
    final lines = [
      if (several && !pasted.isTooLong)
        for (final line in pasted.lines) _session.parse(line, pasted: true),
    ];
    final isLineTooLong = lines.any((line) => line.titleProblem != null);
    final isRestTooLong = several && pasted.isRestTooLong;
    final problem = text.trim().isEmpty
        ? null
        : several && pasted.isTooLong
        ? strings.linesTooMany
        : switch (draft.titleProblem) {
            TitleProblem.empty => several ? null : strings.titleEmpty,
            TitleProblem.tooLong => strings.titleTooLong,
            null => null,
          };
    final canSave = text.trim().isNotEmpty && problem == null;
    // These stand in the way of one of the two choices only.
    final half = isLineTooLong
        ? strings.titleTooLong
        : isRestTooLong
        ? strings.bodyLimit
        : several && draft.titleProblem == TitleProblem.empty
        ? strings.titleEmpty
        : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + max(MediaQuery.viewInsetsOf(context).bottom, MediaQuery.viewPaddingOf(context).bottom),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              maxLines: 5,
              minLines: 1,
              keyboardType: TextInputType.text,
              textInputAction: TextInputAction.send,
              textCapitalization: TextCapitalization.sentences,
              onEditingComplete: () {},
              onSubmitted: (_) => canSave && !several ? _save([draft]) : _focus.requestFocus(),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: strings.quickAddHint,
                errorText: _refused ? strings.captureRefused : problem ?? half,
                errorMaxLines: 3,
                suffixIcon: several
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.send),
                        tooltip: strings.save,
                        onPressed: canSave ? () => _save([draft]) : null,
                      ),
              ),
            ),
            const SizedBox(height: 8),
            if (_saved)
              Row(
                children: [
                  const Icon(Icons.check),
                  const SizedBox(width: 8),
                  Expanded(child: Semantics(liveRegion: true, child: Text(strings.saved))),
                  TextButton(
                    onPressed: () {
                      _session.undo(_action);
                      setState(() => _saved = false);
                    },
                    child: Text(strings.undo),
                  ),
                ],
              ),
            if (several) ...[
              FilledButton.tonal(
                onPressed: canSave && !isLineTooLong ? () => _save(lines) : null,
                child: Text(strings.linesEach(pasted.lines.length)),
              ),
              TextButton(
                onPressed: canSave && draft.titleProblem == null && !isRestTooLong
                    ? () => _save([draft], body: pasted.rest)
                    : null,
                child: Text(strings.linesBody),
              ),
            ] else if (text.trim().isNotEmpty)
              _Preview(session: _session, draft: draft, format: format, text: text, onKeep: _keepAsText),
          ],
        ),
      ),
    );
  }

  /// A backslash before a token keeps its words in the title (CAP-009).
  void _keepAsText(Token token) => _text.value = TextEditingValue(
    text: _text.text.replaceRange(token.start, token.start, r'\'),
    selection: TextSelection.collapsed(offset: _text.text.length + 1),
  );
}

/// What will be saved, and one chip for each token: tapping it gives its words back to the title.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.session,
    required this.draft,
    required this.format,
    required this.text,
    required this.onKeep,
  });

  final Session session;
  final Draft draft;
  final Format format;
  final String text;
  final void Function(Token) onKeep;

  @override
  Widget build(BuildContext context) {
    final strings = format.strings, theme = Theme.of(context);
    final date = draft.dueDate;
    final passed = !draft.isNote && draft.reminders.isNotEmpty && session.draftHasPassed(draft);
    final result = [
      if (draft.isNote) strings.note,
      if (date != null) format.due(date, draft.dueMinute),
      draft.project ?? strings.tabInbox,
      for (final tag in draft.tags) '@$tag',
      if (draft.priority < 4) 'P${draft.priority}', // not shown: the mark of UIX-004, the same in every language
      if (draft.estimate case final minutes?) format.length(minutes),
      if (!draft.isNote && !passed) draft.reminders.isEmpty ? strings.noReminder : format.level(draft.level!),
    ];
    final warnings = [
      if (session.unarchives(draft.project) case final name?) strings.willUnarchive(name),
      if (passed) strings.passed,
      if (draft.weekdayDiffers) strings.weekdayDiffers(format.dayOfMonth(date!), format.weekday(date.weekday)),
      if (draft.reminderNeedsDate) strings.reminderNeedsDate,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (draft.title.isNotEmpty) Text(draft.title, style: theme.textTheme.titleMedium),
        Text(result.join(' · '), style: theme.textTheme.bodyMedium),
        for (final warning in warnings)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 20, color: theme.colorScheme.error),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(warning, style: TextStyle(color: theme.colorScheme.error)),
                ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            for (final token in draft.tokens)
              InputChip(
                label: Text(text.substring(token.start, token.end)),
                materialTapTargetSize: MaterialTapTargetSize.padded,
                deleteIcon: const Icon(Icons.close, size: 18),
                deleteButtonTooltipMessage: strings.keepAsText(text.substring(token.start, token.end)),
                tooltip: strings.keepAsText(text.substring(token.start, token.end)),
                onDeleted: () => onKeep(token),
                onPressed: () => onKeep(token),
              ),
          ],
        ),
      ],
    );
  }
}
