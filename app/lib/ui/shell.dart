import 'package:material_ui/material_ui.dart';

import '../domain/quick_add.dart' show Language;
import '../domain/runs.dart';
import '../domain/settings.dart';
import '../domain/zone.dart';
import '../l10n/strings.g.dart';
import 'actions.dart';
import 'format.dart';
import 'lists.dart';
import 'places.dart';
import 'quick_add.dart';
import 'selection.dart';
import 'session.dart';
import 'settings_page.dart';

/// The four tabs of UIX-001.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.session});

  final Session session;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  var _tab = 0;

  Session get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onChange);
    WidgetsBinding.instance.addPostFrameCallback((_) => _session.start(_detail).ignore());
    if (!_session.setting(Setting.onboardingDone)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _welcome());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _session.phoneLanguage = Localizations.localeOf(context).languageCode == Language.fr.name
        ? Language.fr
        : Language.en;
  }

  @override
  void dispose() {
    _session.removeListener(_onChange);
    super.dispose();
  }

  /// The second line of a notification, as it should read on the day it comes: no word like "tomorrow" (REM-009).
  String _detail(Entry entry, Run run) {
    if (!mounted) return '';
    final format = Format(context, _session.days), task = entry.task;
    final comes = toWall(run.start, _session.zone);
    return [
      if ((task.dueDate, task.dueMinute) case (final date?, final minute?))
        dateOf(comes) == date ? format.minute(minute) : format.fullMoment(date.add(Duration(minutes: minute))),
      ?_session.projects[entry.projectId],
    ].join(' · ');
  }

  void _onChange() {
    if (!mounted) return;
    if (_session.takeOpened() case final id?) openEntry(context, _session, _session[id]!);
    final titles = _session.takeRings(), strings = Strings.of(context);
    final text = _session.takeRefused()
        ? strings.notSaved
        : titles.isEmpty
        ? null
        : strings.wouldRing(titles.join(', '));
    if (text == null) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 6),
          persist: MediaQuery.accessibleNavigationOf(context),
          showCloseIcon: true,
        ),
      );
  }

  /// The question of the first start (UIX-013, DAT-008).
  Future<void> _welcome() async {
    await showDialog<void>(
      context: context,
      builder: (context) => ListenableBuilder(
        listenable: _session,
        builder: (context, _) {
          final format = Format(context, _session.days), strings = format.strings;
          return AlertDialog(
            scrollable: true,
            title: Text(strings.welcome),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.welcomeText),
                const SizedBox(height: 12),
                if (_session.isExample) ...[Text(strings.exampleNote), const SizedBox(height: 20)],
                Text(strings.welcomeQuestion, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  icon: const Icon(Icons.schedule),
                  label: Text(format.minute(_session.setting(Setting.dayStart))),
                  onPressed: () async {
                    final minute = await pickMinute(context, _session.setting(Setting.dayStart));
                    if (minute != null) _session.set(Setting.dayStart, minute);
                  },
                ),
                Text(strings.dayStartHelp),
              ],
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(context), child: Text(strings.start))],
          );
        },
      ),
    );
    _session.set(Setting.onboardingDone, true);
    await _session.phone?.askForNotifications();
  }

  Future<void> _moveClock() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final strings = Strings.of(context);
      Widget choice(IconData icon, String text, VoidCallback? move) => ListTile(
        leading: Icon(icon),
        title: Text(text),
        enabled: move != null,
        onTap: move == null
            ? null
            : () {
                Navigator.pop(context);
                move();
              },
      );
      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: Text(strings.clockTitle), subtitle: Text(strings.clockHelp)),
              choice(Icons.notifications_outlined, strings.clockNext, _session.hasNext ? _session.skipToNext : null),
              choice(Icons.add, strings.clockTen, () => _session.skip(const Duration(minutes: 10))),
              choice(Icons.add, strings.clockHour, () => _session.skip(const Duration(hours: 1))),
              choice(Icons.add, strings.clockDay, () => _session.skip(const Duration(days: 1))),
              choice(Icons.restart_alt, strings.clockClear, () {
                ScaffoldMessenger.of(this.context).clearSnackBars();
                _session.clear();
              }),
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final tabs = [
      (strings.tabToday, Icons.today, TodayList(session: _session)),
      (strings.tabInbox, Icons.inbox, EntryList(session: _session, entries: _session.inbox, empty: strings.inboxEmpty)),
      (strings.tabBrowse, Icons.folder_outlined, _browse(strings)),
      (strings.tabMirror, Icons.insights, Center(child: Empty(strings.mirrorSoon))),
    ];
    return SelectionScaffold(
      session: _session,
      appBar: AppBar(
        title: Text(tabs[_tab].$1),
        actions: [
          if (_session.isExample)
            IconButton(icon: const Icon(Icons.more_time), tooltip: strings.clockTitle, onPressed: _moveClock),
        ],
      ),
      body: IndexedStack(index: _tab, children: [for (final (_, _, body) in tabs) body]),
      floatingActionButton: FloatingActionButton(
        tooltip: strings.add,
        onPressed: () => showQuickAdd(context, _session),
        child: const Icon(Icons.add),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() => _tab = tab),
        destinations: [for (final (label, icon, _) in tabs) NavigationDestination(icon: Icon(icon), label: label)],
      ),
    );
  }

  Widget _browse(Strings strings) {
    Widget page(IconData icon, String title, Widget Function() body) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => SessionPage(session: _session, title: title, body: (_) => body()),
        ),
      ),
    );
    return ListView(
      children: [
        page(Icons.date_range, strings.upcoming, () => UpcomingList(session: _session)),
        page(Icons.folder_outlined, strings.projects, () => ProjectList(session: _session)),
        page(
          Icons.notes,
          strings.notes,
          () => EntryList(session: _session, entries: _session.notes, empty: strings.notesEmpty),
        ),
        page(Icons.sell_outlined, strings.tags, () => TagList(session: _session)),
        page(
          Icons.check,
          strings.doneList,
          () => EntryList(session: _session, entries: _session.done, empty: strings.doneEmpty),
        ),
        page(
          Icons.do_not_disturb_on_outlined,
          strings.droppedList,
          () => EntryList(session: _session, entries: _session.dropped, empty: strings.droppedEmpty),
        ),
        page(Icons.archive_outlined, strings.archivedProjects, () => ProjectList(session: _session, archived: true)),
        page(Icons.delete_outline, strings.trash, () => TrashList(session: _session)),
        if (!_session.isExample) page(Icons.notifications_outlined, strings.log, () => DeliveryLog(session: _session)),
        page(Icons.settings_outlined, strings.settings, () => SettingsList(session: _session)),
        listEnd,
      ],
    );
  }
}
