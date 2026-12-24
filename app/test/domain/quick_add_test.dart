import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/nag_plan.dart';
import 'package:nagdone/domain/quick_add.dart';
import 'package:nagdone/domain/settings.dart';
import 'package:nagdone/domain/zone.dart';
import 'package:timezone/data/latest_all.dart';
import 'package:timezone/timezone.dart';

import 'corpus.dart';

/// The milestones whose rows the parser must pass; M2 brings recurrence and M4 the Moments.
const shipped = {'M1'};

void main() {
  initializeTimeZones();
  final paris = getLocation('Europe/Paris');
  final reference = DateTime.utc(2026, 12, 2, 10);

  Draft parse(
    String text, {
    String language = 'en',
    DateTime? now,
    QuickAddSettings settings = const QuickAddSettings(dayStart: 4 * 60),
  }) => parseQuickAdd(
    text,
    now: toInstant(now ?? reference, paris),
    zone: paris,
    language: Language.values.byName(language),
    settings: settings,
  );

  String? date(Draft draft) => draft.dueDate?.toIso8601String().substring(0, 10);
  String? time(Draft draft) {
    String two(int value) => '$value'.padLeft(2, '0');
    final minute = draft.dueMinute;
    return minute == null ? null : '${two(minute ~/ 60)}:${two(minute % 60)}';
  }

  test('CAP-010: a title that is empty, or longer than 500 characters, cannot be saved', () {
    expect(parse('tomorrow 15:00').titleProblem, TitleProblem.empty);
    expect(parse('').titleProblem, TitleProblem.empty);
    expect(parse('milk tomorrow').titleProblem, isNull);
    // As SQLite counts: an emoji is one character, though two units of a Dart string.
    for (final letter in ['a', '😀']) {
      expect(parse(letter * 500).titleProblem, isNull);
      expect(parse(letter * 501).titleProblem, TitleProblem.tooLong);
    }
    expect(parse('${'a' * 500} tomorrow').titleProblem, isNull);
  });

  test('CAP-014: a line that would be left without a title is a plain task with its own words', () {
    Draft line(String text) => parsePastedLine(
      text,
      now: toInstant(reference, paris),
      zone: paris,
      language: Language.en,
      settings: const QuickAddSettings(defaultLevel: NagLevel.nag),
    );
    for (final (text, title) in [('tomorrow', 'tomorrow'), ('!1  @home', '!1 @home'), ('//', '//')]) {
      final draft = line(text);
      expect((draft.title, draft.isNote, draft.dueDate, draft.priority), (title, false, null, 4));
      expect([...draft.tags, ...draft.reminders, ...draft.tokens, draft.level], [NagLevel.nag]);
    }
    expect((line('milk tomorrow').title, line('milk tomorrow').dueDate), ('milk', DateTime.utc(2026, 12, 3)));
  });

  final rows = readCorpus('quick-add').where((row) => shipped.contains(row['since'])).toList();
  test('QLT-003: the corpus has rows', () => expect(rows, isNotEmpty));
  for (final row in rows) {
    test('CAP-003: ${row['id']} ${row['input']}', () {
      final now = row['now'] == '-' ? null : DateTime.parse('${row['now']}:00Z');
      final draft = parse(row['input']!, language: row['lang']!, now: now);
      expect(
        {
          'title': draft.title,
          'kind': draft.isNote ? 'note' : 'task',
          'due_date': date(draft) ?? '-',
          'due_time': time(draft) ?? '-',
          'project': draft.project ?? '-',
          'tags': draft.tags.isEmpty ? '-' : draft.tags.join(','),
          'priority': '${draft.priority}',
          'level': draft.level?.name ?? '-',
          'est_min': '${draft.estimate ?? '-'}',
          'reminders': draft.reminders.isEmpty ? '-' : draft.reminders.join(','),
        },
        {
          for (final column in [
            'title', 'kind', 'due_date', 'due_time', 'project', 'tags', 'priority', 'level', 'est_min', 'reminders', //
          ])
            column: row[column],
        },
      );
    });
  }

  test('DAT-008: the day starts at midnight unless the caller says otherwise, as the setting does', () {
    expect(const QuickAddSettings().dayStart, Setting.dayStart.read(null));
  });

  test('DAT-008: with a day that starts at midnight, a line typed at half past midnight counts from the new day', () {
    for (final (input, due) in [
      ('call today', '2026-12-03'),
      ('call tomorrow', '2026-12-04'),
      ('call today 9:00', '2026-12-03 09:00'),
      ('call tomorrow 0:15', '2026-12-04 00:15'),
      ('call thursday', '2026-12-10'),
      ('call friday', '2026-12-04'),
      ('call tonight', '2026-12-03 20:00'),
      ('call in 3 days', '2026-12-06'),
      ('call 0:15', '2026-12-04 00:15'),
      ('call at midnight', '2026-12-04 00:00'),
    ]) {
      final draft = parse(input, now: DateTime.utc(2026, 12, 3, 0, 30), settings: const QuickAddSettings());
      expect([date(draft), time(draft)].nonNulls.join(' '), due, reason: input);
    }
  });

  test('CAP-004: a weekday before a date that falls on another day is told, and the date counts', () {
    for (final (language, input, differs) in [
      ('fr', 'dentiste vendredi 15 décembre', true),
      ('fr', 'dentiste mardi 15 décembre', false),
      ('fr', 'dentiste vendredi le 15', true),
      ('fr', 'dentiste 15 décembre', false),
      ('fr', 'vendredi appeler Ali 15 décembre', false),
      ('en', 'dentist fri 15/12', true),
      ('en', 'dentist tuesday, december 15th', false),
      ('en', 'dentist friday 9:00', false),
      ('en', 'dentist next friday 15 dec', true),
      ('fr', 'dentiste mardi prochain 15/12', false),
      ('en', 'dentist friday 15 people', false),
      ('en', 'dentist friday 15 dec then 16 dec', false),
    ]) {
      expect(parse(input, language: language).weekdayDiffers, differs, reason: input);
    }
    final draft = parse('dentiste vendredi 15 décembre 14h', language: 'fr');
    expect([for (final token in draft.tokens) (token.start, token.end)], [(9, 29), (30, 33)]);
    expect(parse(r'dentiste \vendredi 15 décembre', language: 'fr').title, 'dentiste vendredi 15 décembre');
  });

  // Rules of chapter 4 that no corpus row covers.
  void check(String rule, String input, String title, {String language = 'en', String? due, DateTime? now}) =>
      test('$rule: $input', () {
        final draft = parse(input, language: language, now: now);
        final at = [date(draft), time(draft)].nonNulls.join(' ');
        expect((draft.title, at), (title, due ?? ''));
      });

  check('CAP-003', 'call Sam TOMORROW', 'call Sam', due: '2026-12-03');
  check('CAP-003', "appeler Sam aujourd’hui", 'appeler Sam', language: 'fr', due: '2026-12-02');
  check('CAP-003', 'fe\u0301te 15 de\u0301c', 'fe\u0301te', language: 'fr', due: '2026-12-15');
  check('CAP-003', 'mail a@b.com', 'mail a@b.com');
  check('CAP-003', 'great!! news', 'great!! news');
  check('CAP-004', 'plan the week', 'plan the week');
  check('CAP-004', 'visa 29/2', 'visa', due: '2028-02-29');
  check('CAP-004', 'visa 29/2/2027', 'visa 29/2/2027');
  check('CAP-004', 'loyer le 1', 'loyer', language: 'fr', due: '2027-01-01');
  check('CAP-004', 'loyer le 31', 'loyer', language: 'fr', due: '2027-01-31', now: DateTime.utc(2027, 1, 31, 10));
  check('CAP-004', 'visite le 31', 'visite', language: 'fr', due: '2027-03-31', now: DateTime.utc(2027, 2, 10, 10));
  check('CAP-004', 'dentist wednesday', 'dentist', due: '2026-12-09');
  check('CAP-004', 'dentiste vendredi le 4 décembre', 'dentiste', language: 'fr', due: '2026-12-04');
  check('CAP-004', 'dentist next tuesday 15 december', 'dentist', due: '2026-12-15');
  check('CAP-004', 'dentist on friday, 4 december', 'dentist', due: '2026-12-04');
  check('CAP-005', 'call at 12am', 'call', due: '2026-12-03 00:00');
  check('CAP-005', 'call 12pm', 'call', due: '2026-12-02 12:00');
  check('CAP-005', 'shift 24h', 'shift 24h');
  check('CAP-005', 'call 13pm', 'call 13pm');
  check('CAP-005', 'call today at midnight', 'call', due: '2026-12-03 00:00');
  check('CAP-005', 'call at 7 tonight', 'call', due: '2026-12-02 19:00');
  check('CAP-006', 'call today 9:00', 'call', due: '2026-12-03 09:00', now: DateTime.utc(2026, 12, 3, 0, 30));
  check('CAP-006', 'call today', 'call', due: '2026-12-02', now: DateTime.utc(2026, 12, 3, 0, 30));
  check('CAP-006', 'call 10:00', 'call', due: '2026-12-03 10:00');
  check('CAP-006', 'friday call monday', 'friday call', due: '2026-12-07');
  check('CAP-006', 'from 9:00 to 17:00', 'from 9:00 to', due: '2026-12-02 17:00');
  check('CAP-005', 'tea in 1 min', 'tea', due: '2026-12-02 10:01');
  check('CAP-008', 'mon rendez-vous', 'mon rendez-vous', language: 'fr');
  check('CAP-008', 'dem report', 'dem report');
  check('CAP-008', 'rapport tod', 'rapport tod', language: 'fr');
  check('CAP-008', 'visite 5 feb', 'visite 5 feb', language: 'fr');
  check('CAP-008', 'buy a 5 pack', 'buy a 5 pack');
  check('CAP-008', 'order a noon meal', 'order a meal', due: '2026-12-02 12:00');
  check('CAP-008', 'dîner à 8 demain', 'dîner', due: '2026-12-03 08:00');
  check('CAP-005', 'diner a 5', 'diner', language: 'fr', due: '2026-12-02 17:00');
  check('CAP-003', 'vendredi prochaine étape', 'prochaine étape', language: 'fr', due: '2026-12-04');
  check('CAP-003', 'write on tomorrow', 'write on', due: '2026-12-03');
  check('CAP-003', 'trip on dec 15 by 9:00', 'trip', due: '2026-12-15 09:00');
  check('CAP-009', r'\// not a note', '// not a note');
  check('CAP-009', r'watch \next friday', 'watch next friday');
  check('CAP-009', r'path C:\dir', r'path C:\dir');
  check('CAP-009', 'a 5" pipe', 'a 5" pipe');

  test('CAP-005: "in N minutes" is rounded up to the minute', () {
    final draft = parse('tea in 5 min', now: DateTime.utc(2026, 12, 2, 10, 0, 1));
    expect((date(draft), time(draft)), ('2026-12-02', '10:06'));
  });

  test('CAP-005: "in 2 hours" counts elapsed time over a clock change', () {
    final draft = parse('call in 2 hours', now: DateTime.utc(2027, 3, 28, 1, 30));
    expect((date(draft), time(draft)), ('2027-03-28', '04:30'));
  });

  test('CAP-004: next week starts on the day of the setting', () {
    final draft = parse('plan next week', settings: const QuickAddSettings(weekStart: DateTime.sunday));
    expect(date(draft), '2026-12-06');
  });

  test('CAP-005: tonight at 1:30 is after midnight also when the day starts at midnight', () {
    final draft = parse('taxi tonight 1:30', settings: const QuickAddSettings(dayStart: 0));
    expect((date(draft), time(draft)), ('2026-12-03', '01:30'));
  });

  test('CAP-009: of two projects the last is taken', () {
    final draft = parse('fix #home #"two words"');
    expect((draft.title, draft.project), ('fix #home', 'two words'));
  });

  test('CAP-003: a reminder with no date stays text and the draft says so', () {
    expect(parse('call Sam ^15m').reminderNeedsDate, isTrue);
    expect(parse('call Sam friday ^15m').reminderNeedsDate, isFalse);
    expect(parse('call Sam friday ^29d').title, 'call Sam ^29d');
  });

  test('REM-004: no automatic reminder when the setting is off', () {
    final draft = parse('call 15:00 ^15m', settings: const QuickAddSettings(autoReminderTimed: false));
    expect(draft.reminders, [-15]);
  });

  test('CAP-011: chips carry their place in the text, and a backslash before one turns it back into text', () {
    const text = 'sunset photos sat 17:00';
    final draft = parse(text);
    expect([for (final token in draft.tokens) text.substring(token.start, token.end)], ['sat', '17:00']);
    final first = draft.tokens.first;
    final undone = parse(text.replaceRange(first.start, first.start, r'\'));
    expect((undone.title, date(undone), time(undone)), ('sunset photos sat', '2026-12-02', '17:00'));
  });

  test('CAP-011: a backslash before any chip of the corpus gives its words back to the title', () {
    for (final row in rows) {
      final text = row['input']!;
      final language = row['lang']!;
      for (final token in parse(text, language: language).tokens) {
        final words = text.substring(token.start, token.end).replaceAll('"', '');
        final undone = parse(text.replaceRange(token.start, token.start, r'\'), language: language);
        expect(undone.title.replaceAll('"', ''), contains(words), reason: '${row['id']}: $words');
      }
    }
  });

  test('CAP-013: a 200-character text parses quickly on this machine', () {
    final inputs = [for (final row in rows) row['input']!.padRight(200, ' word')];
    for (final input in inputs) {
      parse(input);
    }
    final watch = Stopwatch()..start();
    for (final input in inputs) {
      parse(input);
    }
    expect(watch.elapsedMilliseconds / inputs.length, lessThan(20));
  });
}
