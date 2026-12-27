import 'package:material_ui/material_ui.dart';

import '../l10n/strings.g.dart';
import 'actions.dart';
import 'session.dart';

/// The rows picked on one page, begun with a long press (TSK-010).
class Selection extends ChangeNotifier {
  final ids = <String>{};

  void toggle(String id) {
    if (!ids.remove(id)) ids.add(id);
    notifyListeners();
  }

  void clear() {
    ids.clear();
    notifyListeners();
  }
}

/// Gives the rows below it the selection of their page.
class SelectionScope extends InheritedNotifier<Selection> {
  const SelectionScope({super.key, required Selection selection, required super.child}) : super(notifier: selection);

  static Selection? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<SelectionScope>()?.notifier;
}

/// A page whose bar turns into the actions for the selected rows. What it is built from follows the session.
class SelectionScaffold extends StatefulWidget {
  const SelectionScaffold({
    super.key,
    required this.session,
    required this.appBar,
    required this.body,
    this.floatingActionButton,
    this.bottomNavigationBar,
  });

  final Session session;
  final PreferredSizeWidget appBar;
  final Widget body;
  final Widget? floatingActionButton, bottomNavigationBar;

  @override
  State<SelectionScaffold> createState() => _SelectionScaffoldState();
}

class _SelectionScaffoldState extends State<SelectionScaffold> {
  final _selection = Selection();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SelectionScope(
    selection: _selection,
    child: ListenableBuilder(
      listenable: _selection,
      builder: (context, _) {
        // One can have gone meanwhile, with its parent or from outside the app.
        _selection.ids.removeWhere((id) => widget.session[id]?.deletedAt != null || widget.session[id] == null);
        final isOn = _selection.ids.isNotEmpty;
        return PopScope(
          canPop: !isOn,
          onPopInvokedWithResult: (didPop, _) => didPop ? null : _selection.clear(),
          child: Scaffold(
            appBar: isOn ? _bar(context) : widget.appBar,
            body: widget.body,
            floatingActionButton: isOn ? null : widget.floatingActionButton,
            bottomNavigationBar: isOn ? null : widget.bottomNavigationBar,
          ),
        );
      },
    ),
  );

  AppBar _bar(BuildContext context) {
    final strings = Strings.of(context), session = widget.session;
    final entries = [for (final id in _selection.ids) session[id]!];
    // A note has nothing to complete and no date (NTE-004), a closed task neither any more.
    final areOpenTasks = entries.every((entry) => !entry.isNote && entry.isOpen);
    Widget action(IconData icon, String tooltip, Future<bool> Function() act) => IconButton(
      icon: Icon(icon),
      tooltip: tooltip,
      onPressed: () async {
        if (await act() && mounted) _selection.clear();
      },
    );
    return AppBar(
      backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
      leading: IconButton(icon: const Icon(Icons.close), tooltip: strings.endSelection, onPressed: _selection.clear),
      titleSpacing: 0,
      title: Text('${entries.length}', semanticsLabel: strings.selected(entries.length)),
      actions: [
        if (areOpenTasks) ...[
          action(Icons.check, strings.complete, () => complete(context, session, entries)),
          action(Icons.edit_calendar_outlined, strings.reschedule, () => reschedule(context, session, entries)),
        ],
        action(Icons.drive_file_move_outline, strings.moveToProject, () => moveToProject(context, session, entries)),
        action(Icons.delete_outline, strings.delete, () async => delete(context, session, entries)),
      ],
    );
  }
}
