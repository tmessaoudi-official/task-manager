import 'package:material_ui/material_ui.dart';

import '../domain/nag_plan.dart';
import '../domain/quick_add.dart' show Language;
import '../domain/settings.dart';
import 'actions.dart';
import 'format.dart';
import 'lists.dart';
import 'session.dart';

/// The settings that the finished rules read (UIX-012).
class SettingsList extends StatelessWidget {
  const SettingsList({super.key, required this.session});

  final Session session;

  @override
  Widget build(BuildContext context) {
    final format = Format(context, session.days), strings = format.strings;

    Widget choice<T>(String title, Setting<T> setting, Map<T, String> values) => ListTile(
      title: Text(title),
      subtitle: Text(values[session.setting(setting)]!),
      onTap: () async {
        final chosen = await showDialog<(T,)>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(title),
            children: [
              for (final MapEntry(key: value, value: label) in values.entries)
                ListTile(
                  title: Text(label),
                  trailing: value == session.setting(setting) ? const Icon(Icons.check) : null,
                  selected: value == session.setting(setting),
                  onTap: () => Navigator.pop(context, (value,)),
                ),
            ],
          ),
        );
        if (chosen != null) session.set(setting, chosen.$1);
      },
    );

    Widget clock(String title, Setting<int> setting, [String? help]) => ListTile(
      title: Text(title),
      subtitle: help == null ? null : Text(help),
      trailing: Text(format.minute(session.setting(setting)), style: Theme.of(context).textTheme.bodyLarge),
      onTap: () async {
        final minute = await pickMinute(context, session.setting(setting));
        if (minute != null) session.set(setting, minute);
      },
    );

    return ListView(
      children: [
        choice(strings.language, Setting.language, {
          null: strings.system,
          Language.en: 'English', // not shown: each language names itself
          Language.fr: 'Français', // not shown: each language names itself
        }),
        choice(strings.theme, Setting.theme, {
          ThemeChoice.system: strings.system,
          ThemeChoice.light: strings.light,
          ThemeChoice.dark: strings.dark,
        }),
        choice(strings.weekStart, Setting.weekStart, {for (var day = 1; day <= 7; day++) day: format.weekday(day)}),
        clock(strings.dayStart, Setting.dayStart, strings.dayStartHelp),
        Heading(strings.reminders),
        choice(strings.defaultLevel, Setting.defaultLevel, {
          for (final level in NagLevel.values) level: format.level(level),
        }),
        SwitchListTile(
          title: Text(strings.autoReminder),
          value: session.setting(Setting.autoReminderTimed),
          onChanged: (value) => session.set(Setting.autoReminderTimed, value),
        ),
        clock(strings.allDayReminder, Setting.allDayReminder),
        clock(strings.quietStart, Setting.quietStart),
        clock(strings.quietEnd, Setting.quietEnd),
        clock(strings.morning, Setting.morning),
        clock(strings.afternoon, Setting.afternoon),
        clock(strings.evening, Setting.evening),
        clock(strings.night, Setting.night),
      ],
    );
  }
}
