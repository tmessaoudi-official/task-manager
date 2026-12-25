import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/quick_add.dart';
import 'package:nagdone/domain/settings.dart';

/// The table of section 2.3, by key: default and scope. Expected values live there and nowhere else.
Map<String, (String, String)> readTable() {
  final text = File('../docs/spec/02-data-model.md').readAsStringSync();
  final section = text.split('## 2.3 Settings')[1].split('\n## ')[0];
  return {
    for (final row in RegExp(r'^\| `(\w+)` \| (?:`([^`]*)`|empty) \| (\w+) \|', multiLine: true).allMatches(section))
      row[1]!: (row[2] ?? '', row[3]!),
  };
}

void main() {
  final table = readTable();

  test('DAT-011: every key of the table, and no other, with its default and its scope', () {
    expect(table, hasLength(33));
    expect({
      for (final setting in Setting.all) setting.key: (setting.defaultText, setting.perDevice ? 'device' : 'user'),
    }, table);
  });

  test('DAT-011: a missing row reads as the default, and a value is written as it was read', () {
    for (final setting in Setting.all) {
      expect(setting.write(setting.read(null)), setting.defaultText, reason: setting.key);
    }
    expect(Setting.dayStart.read(null), 0);
    expect(Setting.weekStart.read(null), DateTime.monday);
    expect(Setting.defaultLevel.read(null), NagLevel.nudge);
    expect(Setting.workDays.read(null), {1, 2, 3, 4, 5});
    expect(Setting.language.read(null), isNull);
    expect(Setting.lastSelfTestAt.read(null), isNull);
    expect(Setting.adaptiveOff.read(null), isEmpty);
  });

  test('DAT-011: values other than the default', () {
    expect(Setting.language.read('fr'), Language.fr);
    expect(Setting.weekStart.read('SU'), DateTime.sunday);
    expect(Setting.quietStart.read('23:59'), 23 * 60 + 59);
    expect(Setting.adaptiveOff.read('a,b'), {'a', 'b'});
    expect(Setting.workDays.write({6, 1}), 'MO,SA');
    expect(
      Setting.lastSelfTestAt.read('1796200000000'),
      DateTime.fromMillisecondsSinceEpoch(1796200000000, isUtc: true),
    );
    expect(Setting.lastSelfTestLateMs.read('0'), 0);
    expect(Setting.theme.write(ThemeChoice.dark), 'dark');
  });

  for (final (setting, values) in <(Setting<Object?>, List<String>)>[
    (Setting.quietStart, ['25:00', '24:00', '12:60', '9:00', '09:00:00', '09:00 ', '', '-1:00', '٠٩:٠٠']),
    (Setting.language, ['de', 'EN', '']),
    (Setting.weekStart, ['mo', 'MO,TU', '']),
    (Setting.workDays, ['MO,,TU', 'MO,XX', 'MO,MO']),
    (Setting.defaultLevel, ['loud', '']),
    (Setting.autoReminderTimed, ['1', 'True', '']),
    (Setting.defaultEstimate, ['0', '1441', '-5', '3.5', '', '0x1E', ' 30', '+30', '030']),
    (Setting.workBreak, ['-1', '1441']),
    (Setting.backupKeep, ['0', '10000', '']),
    (Setting.lastSelfTestAt, ['2026-12-02', '-1', '253402300800000', '99999999999999999']),
    (Setting.theme, ['blue']),
    (Setting.adaptiveOff, [',', 'a,', 'a,a']),
  ]) {
    test('DAT-011: ${setting.key} refuses ${values.join(' | ')}', () {
      for (final value in values) {
        expect(
          () => setting.read(value),
          throwsA(isA<InvalidSetting>().having((e) => (e.key, e.value), 'what', (setting.key, value))),
          reason: '"$value"',
        );
      }
    });
  }

  test('DAT-011: the smallest and the largest number of each setting', () {
    for (final (setting, values) in <(Setting<Object?>, List<String>)>[
      (Setting.workBreak, ['0', '1440']),
      (Setting.defaultEstimate, ['1', '1440']),
      (Setting.backupKeep, ['1', '9999']),
      (Setting.lastBackupAt, ['0', '253402300799999']),
      (Setting.lastSelfTestLateMs, ['0', '253402300799999']),
    ]) {
      for (final value in values) {
        expect('${(setting as dynamic).write(setting.read(value))}', value, reason: setting.key);
      }
    }
  });

  test('DAT-011: a value that could not be read again is not written', () {
    expect(() => Setting.quietStart.write(1440), throwsA(isA<InvalidSetting>()));
    expect(() => Setting.defaultEstimate.write(0), throwsA(isA<InvalidSetting>()));
  });
}
