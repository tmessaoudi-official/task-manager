import 'nag_plan.dart';
import 'quick_add.dart';

/// A stored or entered text that is no value of the setting [key].
class InvalidSetting implements Exception {
  const InvalidSetting(this.key, this.value);

  final String key, value;

  @override
  String toString() => 'InvalidSetting: "$value" is no value of $key';
}

enum ThemeChoice { system, light, dark }

/// One key of the settings table (DAT-011, section 2.3 of the spec), with the type of its value.
///
/// Times of day are minutes after midnight, weekdays count as in [DateTime.weekday], and null means "empty" or "system".
class Setting<T> {
  Setting._(this.key, this.defaultText, this._codec, {this.perDevice = false});

  static final language = Setting._('language', 'system', _orNull(_oneOf(Language.values), 'system'));
  static final weekStart = Setting._('week_start', 'MO', _weekday);
  static final dayStart = Setting._('day_start', '04:00', _clock);
  static final quietStart = Setting._('quiet_start', '22:00', _clock);
  static final quietEnd = Setting._('quiet_end', '07:00', _clock);
  static final defaultLevel = Setting._('default_nag_level', 'nudge', _oneOf(NagLevel.values));
  static final autoReminderTimed = Setting._('auto_reminder_timed', 'true', _flag);
  static final allDayReminder = Setting._('all_day_reminder_time', '09:00', _clock);
  static final morning = Setting._('daypart_morning', '09:00', _clock);
  static final afternoon = Setting._('daypart_afternoon', '14:00', _clock);
  static final evening = Setting._('daypart_evening', '18:00', _clock);
  static final night = Setting._('daypart_night', '20:00', _clock);
  static final workStart = Setting._('work_start', '09:00', _clock);
  static final workEnd = Setting._('work_end', '18:00', _clock);
  static final workBreak = Setting._('work_break_min', '60', _number(0, _dayMinutes));
  static final workDays = Setting._('work_days', 'MO,TU,WE,TH,FR', _weekdays);
  static final defaultEstimate = Setting._('default_est_min', '30', _number(1, _dayMinutes));
  static final shutdownEnabled = Setting._('shutdown_enabled', 'true', _flag);
  static final shutdownTime = Setting._('shutdown_time', '18:30', _clock);
  static final detectCommitments = Setting._('detect_commitments', 'true', _flag);
  static final adaptiveOff = Setting._('adaptive_off', '', _names);
  static final calendarBusy = Setting._('calendar_busy', 'false', _flag, perDevice: true);
  static final fullscreenAlarm = Setting._('fullscreen_alarm', 'false', _flag, perDevice: true);
  static final hideTitles = Setting._('hide_titles', 'false', _flag, perDevice: true);
  static final backupEnabled = Setting._('backup_enabled', 'false', _flag, perDevice: true);
  static final backupFolder = Setting._('backup_folder', '', _orNull(_text, ''), perDevice: true);
  static final backupKeep = Setting._('backup_keep', '14', _number(1, 9999), perDevice: true);
  static final lastBackupAt = Setting._('last_backup_ok_at', '', _orNull(_instant, ''), perDevice: true);
  static final onboardingDone = Setting._('onboarding_done', 'false', _flag, perDevice: true);
  static final lastSelfTestAt = Setting._('last_self_test_at', '', _orNull(_instant, ''), perDevice: true);
  static final lastSelfTestLateMs = Setting._(
    'last_self_test_late_ms',
    '',
    _orNull(_number(0, _lastInstant), ''),
    perDevice: true,
  );
  static final lastSelfTestBuild = Setting._('last_self_test_build', '', _orNull(_text, ''), perDevice: true);
  static final theme = Setting._('theme', 'system', _oneOf(ThemeChoice.values), perDevice: true);

  static final List<Setting<Object?>> all = [
    language, weekStart, dayStart, quietStart, quietEnd, defaultLevel, autoReminderTimed, allDayReminder, //
    morning, afternoon, evening, night, workStart, workEnd, workBreak, workDays, defaultEstimate,
    shutdownEnabled, shutdownTime, detectCommitments, adaptiveOff, calendarBusy, fullscreenAlarm, hideTitles,
    backupEnabled, backupFolder, backupKeep, lastBackupAt, onboardingDone, lastSelfTestAt, lastSelfTestLateMs,
    lastSelfTestBuild, theme,
  ];

  final String key;

  /// The text that a missing row stands for.
  final String defaultText;

  /// Kept on this phone and never exported (SAF-007).
  final bool perDevice;
  final _Codec<T> _codec;

  /// The value of the row [stored], or the default when there is none. Throws [InvalidSetting].
  T read(String? stored) {
    final text = stored ?? defaultText, value = _codec.read(text);
    // Each value has one spelling, so that a changed row means a changed setting.
    if (value == null || _codec.write(value.$1) != text) throw InvalidSetting(key, text);
    return value.$1;
  }

  /// The text to store for [value]. Throws [InvalidSetting] when it could not be read again.
  String write(T value) {
    final text = _codec.write(value);
    read(text);
    return text;
  }
}

/// How values are read, null when the text is none, and written.
typedef _Codec<T> = ({(T,)? Function(String text) read, String Function(T value) write});

const _dayMinutes = 24 * 60, _lastInstant = 253402300799999; // the end of the year 9999
const _dayNames = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

final _Codec<bool> _flag = (
  read: (text) => switch (text) {
    'true' => (true,),
    'false' => (false,),
    _ => null,
  },
  write: (value) => '$value',
);

final _Codec<String> _text = (read: (text) => (text,), write: (value) => value);

final _Codec<int> _clock = (
  read: (text) {
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(text);
    return match == null ? null : (int.parse(match[1]!) * 60 + int.parse(match[2]!),);
  },
  write: (value) => '${'${value ~/ 60}'.padLeft(2, '0')}:${'${value % 60}'.padLeft(2, '0')}',
);

final _Codec<int> _weekday = (
  read: (text) => _dayNames.contains(text) ? (_dayNames.indexOf(text) + 1,) : null,
  write: (value) => _dayNames[value - 1],
);

final _Codec<Set<int>> _weekdays = (
  read: (text) {
    final days = [if (text.isNotEmpty) ...text.split(',').map(_dayNames.indexOf)];
    return days.contains(-1) ? null : ({for (final day in days) day + 1},);
  },
  write: (value) => (value.toList()..sort()).map(_weekday.write).join(','),
);

final _Codec<Set<String>> _names = (
  read: (text) {
    final names = [if (text.isNotEmpty) ...text.split(',')];
    return names.contains('') ? null : (names.toSet(),);
  },
  write: (value) => value.join(','),
);

final _Codec<DateTime> _instant = (
  read: (text) => switch (_number(0, _lastInstant).read(text)) {
    (final value,) => (DateTime.fromMillisecondsSinceEpoch(value, isUtc: true),),
    null => null,
  },
  write: (value) => '${value.millisecondsSinceEpoch}',
);

_Codec<int> _number(int min, int max) => (
  read: (text) => switch (int.tryParse(text)) {
    final value? when value >= min && value <= max => (value,),
    _ => null,
  },
  write: (value) => '$value',
);

_Codec<E> _oneOf<E extends Enum>(List<E> values) => (
  read: (text) => switch (values.where((value) => value.name == text).firstOrNull) {
    final value? => (value,),
    null => null,
  },
  write: (value) => value.name,
);

/// A value that can be missing, written as [none].
_Codec<T?> _orNull<T extends Object>(_Codec<T> codec, String none) => (
  read: (text) => text == none ? (null,) : codec.read(text),
  write: (value) => value == null ? none : codec.write(value),
);
