import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/names.dart';
import '../l10n/strings.g.dart';

/// Asks before what has no way back.
Future<bool> confirm(BuildContext context, {required String text, required String action}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(Strings.of(context).cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// One of [values], each with its label; null when the user goes back.
Future<(T,)?> chooseOne<T>(
  BuildContext context, {
  required String title,
  required Map<T, String> values,
  required T? current,
  Widget Function(T)? icon,
}) => showDialog<(T,)>(
  context: context,
  builder: (context) => SimpleDialog(
    title: Text(title),
    children: [
      for (final MapEntry(key: value, value: label) in values.entries)
        ListTile(
          leading: icon?.call(value),
          title: Text(label),
          trailing: value == current ? const Icon(Icons.check) : null,
          selected: value == current,
          onTap: () => Navigator.pop(context, (value,)),
        ),
    ],
  ),
);

/// Asks for a length in minutes, hours or days, from 1 minute to [most]; null when the user goes back.
Future<int?> askLength(BuildContext context, {required String title, required int most, required String mostText}) =>
    showDialog<int>(
      context: context,
      builder: (_) => _LengthDialog(title: title, most: most, mostText: mostText),
    );

class _LengthDialog extends StatefulWidget {
  const _LengthDialog({required this.title, required this.most, required this.mostText});

  final String title, mostText;
  final int most;

  @override
  State<_LengthDialog> createState() => _LengthDialogState();
}

class _LengthDialogState extends State<_LengthDialog> {
  final _count = TextEditingController();
  int _unit = 1;

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context), count = int.tryParse(_count.text) ?? 0, length = count * _unit;
    final tooLong = length > widget.most, isGood = length > 0 && !tooLong;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _count,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
            decoration: InputDecoration(labelText: strings.howMany, errorText: tooLong ? widget.mostText : null),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => isGood ? Navigator.pop(context, length) : null,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              for (final (unit, label) in [
                (1, strings.unitMinutes),
                (60, strings.unitHours),
                if (widget.most > 1440) (1440, strings.unitDays),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: unit == _unit,
                  onSelected: (_) => setState(() => _unit = unit),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(strings.cancel)),
        FilledButton(onPressed: isGood ? () => Navigator.pop(context, length) : null, child: Text(strings.save)),
      ],
    );
  }
}

/// Asks for the name of a project or a tag until it is a good one, or null (TSK-005, TSK-006).
///
/// With [known], an existing name is no problem: the names that fit are offered below the field.
Future<String?> askName(
  BuildContext context, {
  required String title,
  required Map<String, String> names,
  required bool isTag,
  String? by,
  bool known = false,
}) => showDialog<String>(
  context: context,
  builder: (_) => _NameDialog(title: title, names: names, isTag: isTag, by: by, known: known),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.names,
    required this.isTag,
    required this.by,
    required this.known,
  });

  final String title;
  final Map<String, String> names;
  final bool isTag, known;
  final String? by;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.names[widget.by]);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context), text = _name.text.trim();
    final found = nameProblem(widget.names, text, by: widget.by, isTag: widget.isTag);
    final problem = widget.known && found == NameProblem.taken ? null : found;
    final fitting = [
      if (widget.known)
        for (final name in widget.names.values)
          if (name.toLowerCase().contains(text.toLowerCase())) name,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    void take() => problem == null ? Navigator.pop(context, text) : null;
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: widget.isTag ? TextCapitalization.none : TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: strings.name,
              errorMaxLines: 3,
              errorText: switch (problem) {
                NameProblem.empty || null => null, // the button says it: nothing is typed yet
                NameProblem.tooLong => strings.nameTooLong(widget.isTag ? maxTagName : maxProjectName),
                NameProblem.notOneWord => strings.nameOneWord,
                NameProblem.taken => strings.nameTaken,
              },
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => take(),
          ),
          for (final name in fitting.take(6))
            ListTile(contentPadding: EdgeInsets.zero, title: Text(name), onTap: () => Navigator.pop(context, name)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(strings.cancel)),
        FilledButton(onPressed: problem == null ? take : null, child: Text(strings.save)),
      ],
    );
  }
}
