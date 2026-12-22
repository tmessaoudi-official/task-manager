import 'package:material_ui/material_ui.dart';

import '../l10n/strings.g.dart';

/// The four tabs of UIX-001. Their content arrives with M1.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  var _tab = 0;

  @override
  Widget build(BuildContext context) {
    final strings = Strings.of(context);
    final tabs = [
      (strings.tabToday, Icons.today, Center(child: Text(strings.todayEmpty))),
      (strings.tabInbox, Icons.inbox, const SizedBox()),
      (strings.tabBrowse, Icons.folder_outlined, const SizedBox()),
      (strings.tabMirror, Icons.insights, const SizedBox()),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(tabs[_tab].$1)),
      body: IndexedStack(index: _tab, children: [for (final (_, _, body) in tabs) body]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() => _tab = tab),
        destinations: [for (final (label, icon, _) in tabs) NavigationDestination(icon: Icon(icon), label: label)],
      ),
    );
  }
}
