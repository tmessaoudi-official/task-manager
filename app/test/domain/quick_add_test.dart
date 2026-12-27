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
      expect((draft.reminderNeedsDate, draft.weekdayDiffers), (false, false));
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

  test('DAT-011: what the caller does not say is as in the table of settings', () {
    const settings = QuickAddSettings();
    expect(
      [
        settings.dayStart,
        settings.weekStart,
        settings.morning,
        settings.afternoon,
        settings.evening,
        settings.night, //
        settings.defaultLevel, settings.autoReminderTimed,
      ],
      [
        for (final setting in <Setting<Object?>>[
          Setting.dayStart, Setting.weekStart, Setting.morning, Setting.afternoon, Setting.evening, Setting.night, //
          Setting.defaultLevel, Setting.autoReminderTimed,
        ])
          setting.read(null),
      ],
    );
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
      ('en', 'dentist friday 12th', true),
      ('fr', 'dentiste vendredi 12', true),
      ('fr', 'dentiste mercredi 2', false),
      ('en', 'dentist friday 11th', false),
      ('en', 'dentist', false),
      ('en', 'dentist 9:00', false),
      ('en', 'dentist friday 15 dec then 16 dec', false),
    ]) {
      expect(parse(input, language: language).weekdayDiffers, differs, reason: input);
    }
    final draft = parse('dentiste vendredi 15 décembre 14h', language: 'fr');
    expect([for (final token in draft.tokens) (token.start, token.end)], [(9, 29), (30, 33)]);
    expect(parse(r'dentiste \vendredi 15 décembre', language: 'fr').title, 'dentiste vendredi 15 décembre');
  });

  test('CAP-003: the words that settle or refuse a form with a second meaning', () {
    final settling =
        'with for in on at by and or to then before after near if from until '
        'avec pour chez en dans sur et ou puis avant apres sauf si au aux';
    for (final word in settling.split(' ')) {
      expect(time(parse('call at 3 $word x')), '15:00', reason: word);
    }
    final articles =
        'un une le la les des du de au aux ce cet mon ma mes son sa ses notre votre leur en|'
        'the a an my your his her our their some of in';
    for (final (index, words) in articles.split('|').indexed) {
      final (language, noun) = [('fr', 'mer'), ('en', 'sun')][index];
      for (final word in words.split(' ')) {
        expect(parse('x $word $noun', language: language).title, 'x $word $noun', reason: word);
      }
    }
    for (final (word, language) in [('jeu', 'fr'), ('mer', 'fr'), ('sun', 'en'), ('sat', 'en'), ('wed', 'en')]) {
      expect(parse('$word x', language: language).dueDate, isNull, reason: word);
      expect(parse('x $word', language: language).dueDate, isNotNull, reason: word);
      expect(parse('$word 15:00 x', language: language).title, 'x', reason: word);
      expect(parse('x $word y', language: language).dueDate, isNull, reason: word);
    }
    for (final fraction in ['1/2', '1/3', '2/3', '1/4', '3/4']) {
      expect(parse('mix $fraction cup').title, 'mix $fraction cup');
      expect(date(parse('dentist $fraction')), isNotNull, reason: fraction);
      expect(date(parse('dentist on $fraction then lunch')), isNotNull, reason: fraction);
    }
    for (final word in ['by', 'before', 'pour', 'avant', "d'ici"]) {
      final draft = parse('cake 3/4 $word 9:00', language: 'fr');
      expect((draft.title, date(draft), time(draft)), ('cake', '2027-04-03', '09:00'), reason: word);
      expect(parse('cake $word vendredi', language: 'fr').title, 'cake', reason: word);
    }
    expect(date(parse('gâteau 3/4 le soir', language: 'fr')), '2027-04-03');
    expect(parse('support 24/7').title, 'support 24/7');
    expect(date(parse('party 24/7 15:00')), '2027-07-24');
    expect(date(parse('party on 24/7')), '2027-07-24');
  });

  test('CAP-004: every name and abbreviation of a month and of a weekday', () {
    for (final (language, months) in [
      (
        'en',
        'january jan|february feb|march mar|april apr|may|june jun|july jul|august aug|september sep sept|october oct|november nov|december dec',
      ),
      (
        'fr',
        'janvier janv|février févr fév|mars|avril avr|mai|juin|juillet juil|août|septembre sept|octobre oct|novembre nov|décembre déc',
      ),
    ]) {
      for (final (index, names) in months.split('|').indexed) {
        for (final name in names.split(' ')) {
          expect(parse('x 5 $name', language: language).dueDate?.month, index + 1, reason: name);
          expect(parse('x 5 $name. 2029', language: language).dueDate, DateTime.utc(2029, index + 1, 5), reason: name);
        }
      }
    }
    for (final (language, days) in [
      ('en', 'monday tuesday wednesday thursday friday saturday sunday'),
      ('fr', 'lundi mardi mercredi jeudi vendredi samedi dimanche'),
    ]) {
      for (final (index, name) in days.split(' ').indexed) {
        for (final written in [name, name.substring(0, 3)]) {
          final found = parse('x $written 15:00', language: language).dueDate!;
          expect((found.weekday, found.isAfter(DateTime.utc(2026, 12, 2))), (index + 1, true), reason: written);
        }
      }
    }
  });

  test('CAP-005: elapsed time, in every way it is written', () {
    for (final (language, input, due) in [
      ('en', 'in 10 min', '10:10'),
      ('en', 'in 10 mins', '10:10'),
      ('en', 'in 10 minute', '10:10'),
      ('en', 'in 10 minutes', '10:10'),
      ('en', 'in 10m', '10:10'),
      ('en', 'in 1 hour', '11:00'),
      ('en', 'in 2 hours', '12:00'),
      ('en', 'in 2 hrs', '12:00'),
      ('en', 'in 1 hr', '11:00'),
      ('en', 'in 2h', '12:00'),
      ('en', 'in 2h59', '12:59'),
      ('en', 'in 1 h 05', '11:05'),
      ('en', 'in an hour', '11:00'),
      ('en', 'in an hour and a half', '11:30'),
      ('en', 'in half an hour', '10:30'),
      ('en', 'in a quarter of an hour', '10:15'),
      ('fr', 'dans 10 min', '10:10'),
      ('fr', 'dans 10 mins', '10:10'),
      ('fr', 'dans 10 minute', '10:10'),
      ('fr', 'dans 10 minutes', '10:10'),
      ('fr', 'dans 10m', '10:10'),
      ('fr', 'dans 1 heure', '11:00'),
      ('fr', 'dans 2 heures', '12:00'),
      ('fr', 'dans 2 h', '12:00'),
      ('fr', 'dans 2h59', '12:59'),
      ('fr', 'dans une heure', '11:00'),
      ('fr', 'dans une heure et demie', '11:30'),
      ('fr', 'dans une demi-heure', '10:30'),
      ('fr', 'dans une demie heure', '10:30'),
      ('fr', "dans un quart d'heure", '10:15'),
      ('fr', "dans trois quarts d'heure", '10:45'),
    ]) {
      final draft = parse('x $input', language: language);
      expect((draft.title, date(draft), time(draft)), ('x', '2026-12-02', due), reason: input);
    }
    expect(parse('stop in 30 m').title, 'stop in 30 m');
    expect(parse('x in 2h60').title, isNot('x'));
  });

  test('CAP-005: clock times, in every way they are written', () {
    for (final (language, input, due) in [
      ('en', 'at 0:30', '00:30'),
      ('en', '23:59', '23:59'),
      ('en', '12am', '00:00'),
      ('en', '12 p.m', '12:00'),
      ('en', '11:59 pm', '23:59'),
      ('en', "7 o'clock", '07:00'),
      ('en', 'at 6 in the morning', '06:00'),
      ('en', '6:15 this evening', '18:15'),
      ('fr', 'à 0h', '00:00'),
      ('fr', '23h59', '23:59'),
      ('fr', '5h', '05:00'),
      ('fr', 'vers 15', '15:00'),
      ('fr', 'à 14 heure', '14:00'),
      ('fr', '14h et quart', '14:15'),
      ('fr', '14h et demi', '14:30'),
      ('fr', 'à 8 heures moins le quart', '07:45'),
      ('fr', 'minuit et demi', '00:30'),
      ('fr', 'midi moins le quart', '11:45'),
      ('fr', '3h du matin', '03:00'),
      ('fr', "3h de l'après-midi", '15:00'),
      ('fr', '3h cet aprem', '15:00'),
      ('fr', '8h ce matin', '08:00'),
      ('fr', '9h ce soir', '21:00'),
    ]) {
      final draft = parse('x $input', language: language);
      expect((draft.title, time(draft)), ('x', due), reason: input);
    }
    for (final input in [
      '24:00',
      'at 24',
      '9:60',
      'à 9h60',
      '15:',
      '0am',
      "13 o'clock 30",
      'at 15 : 30 x',
      '4h',
      '1h',
      '4h59',
      '9 heures',
    ]) {
      expect(parse('x $input y', language: 'fr').dueMinute, isNull, reason: input);
    }
  });

  test('CAP-005: a range is due at its beginning and keeps its words', () {
    for (final (language, input, due) in [
      ('fr', 'de 9h à 10h', '2026-12-03 09:00'),
      ('fr', 'de 14 à 16h', '2026-12-02 14:00'),
      ('fr', 'de 14h à 16', '2026-12-02 14:00'),
      ('fr', 'de 14h15 à 16h30', '2026-12-02 14:15'),
      ('fr', 'de midi à 14h', '2026-12-02 12:00'),
      ('fr', 'entre midi et deux', '2026-12-02 12:00'),
      ('fr', 'entre minuit et 6h', '2026-12-03 00:00'),
      ('fr', '14h–16h', '2026-12-02 14:00'),
      ('fr', 'du 5 au 9 décembre', '2026-12-05'),
      ('fr', 'du 5 décembre au 9', '2026-12-05'),
      ('fr', 'du 1er au 9 décembre', '2026-12-02'),
      ('fr', 'du 1/12 au 9/12', '2026-12-02'),
      ('fr', 'du 28/12 au 3/1', '2026-12-28'),
      ('en', 'from noon to 2pm', '2026-12-02 12:00'),
      ('en', 'from 11 to 1pm', '2026-12-02 11:00'),
      ('en', 'from 2 to 4 p.m.', '2026-12-02 14:00'),
      ('en', 'from 2:00 to 4:00', '2026-12-02 14:00'),
      ('en', 'from 10am until 4pm', '2026-12-03 10:00'),
      ('en', 'from sunday to thursday', '2026-12-06'),
      ('fr', 'de 22h à 23h', '2026-12-02 22:00'),
      ('fr', 'de 20h59 à 21h59', '2026-12-02 20:59'),
      ('fr', '5h-7h', '2026-12-03 05:00'),
      ('en', '2:00-4:00', '2026-12-02 14:00'),
      ('en', 'from 02:00 to 04:00', '2026-12-03 02:00'),
    ]) {
      final draft = parse('x $input', language: language);
      final stays = input.contains('deux') ? 'x entre et deux' : 'x $input';
      expect((draft.title, [date(draft), time(draft)].nonNulls.join(' ')), (stays, due), reason: input);
    }
    for (final input in ['de 2 à 4', 'de 9:60 à 11:70', 'de 25h à 26h', '1h-2h', '7-8h', '10-12', 'du 3 au 5']) {
      final draft = parse('x $input y', language: 'fr');
      expect((draft.title, draft.dueDate, draft.dueMinute), ('x $input y', null, null), reason: input);
    }
    expect(time(parse('x demain 9-10h', language: 'fr')), '09:00');
  });

  test('CAP-011: every text on the way to a finished one can be read, and its tokens lie inside it in order', () {
    final inputs = [
      for (final row in rows) row['input']!,
      'cœur à 15h 🎂 demain',
      'fe\u0301vrier 5 fe\u0301v. a\u0300 9h',
      r'x \15:00 \',
      '🎂',
    ];
    for (final input in inputs) {
      for (var end = 0; end <= input.length; end++) {
        final text = input.substring(0, end);
        for (final language in ['en', 'fr']) {
          var last = 0;
          for (final token in parse(text, language: language).tokens) {
            expect(token.start >= last && token.start <= token.end && token.end <= text.length, isTrue, reason: text);
            last = token.end;
          }
        }
      }
    }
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
  check('CAP-005', 'from 9:00 to 17:00', 'from 9:00 to 17:00', due: '2026-12-03 09:00');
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
  check('CAP-009', '"milk " tomorrow "', 'milk "', due: '2026-12-03');
  check('CAP-009', r'"a" "b \tomorrow c"', r'a b \tomorrow c');

  // Values at the edge of a rule, and forms that differ from a token by one thing.
  check('CAP-003', '14 dec 15', '15', due: '2026-12-14');
  check('CAP-003', '5 dec 15, 2027', '5', due: '2027-12-15');
  check('CAP-003', 'a\u0300 9h payer', 'payer', language: 'fr', due: '2026-12-03 09:00');
  check('CAP-003', 'gâteau 3/4 à 9', 'gâteau', language: 'fr', due: '2027-04-03 09:00');
  check('CAP-003', 'cake 3/4 before 9:00', 'cake', due: '2027-04-03 09:00');
  check('CAP-003', 'look at friday', 'look at', due: '2026-12-04');
  check('CAP-003', 'party at tonight', 'party', due: '2026-12-02 20:00');
  check('CAP-003', 'dîner à demain', 'dîner à', language: 'fr', due: '2026-12-03');
  check('CAP-003', 'dîner à ce soir', 'dîner', due: '2026-12-02 20:00');
  check('CAP-003', 'watch a tonight show', 'watch a show', due: '2026-12-02 20:00');
  check('CAP-003', 'courir le matin', 'courir', language: 'fr', due: '2026-12-03 09:00');
  check('CAP-003', 'acheter le 15:00', 'acheter le', language: 'fr', due: '2026-12-02 15:00');
  check('CAP-003', 'x @"two words"', 'x @"two words"');
  check('CAP-005', 'call at 1', 'call', due: '2026-12-02 13:00');
  check('CAP-005', 'x de 9h60 à 10h', 'x de 9h60', language: 'fr', due: '2026-12-03 10:00');
  check('CAP-005', 'x de 24h à 2h', 'x de 24h', language: 'fr', due: '2026-12-03 02:00');
  check('CAP-005', 'x de 9: à 10h', 'x de 9:', language: 'fr', due: '2026-12-03 10:00');
  check('CAP-005', 'taxi tonight 3:30', 'taxi', due: '2026-12-03 03:30');
  check('CAP-005', 'taxi tonight 4:30', 'taxi', due: '2026-12-02 16:30');
  check('CAP-005', 'call tomorrow afternoon at 12', 'call', due: '2026-12-03 12:00');
  check('CAP-005', 'call tomorrow afternoon at 1', 'call', due: '2026-12-03 13:00');
  check('CAP-005', 'taxi tomorrow evening 3:59am', 'taxi', due: '2026-12-04 03:59');
  check('CAP-005', 'taxi tomorrow evening 4am', 'taxi', due: '2026-12-03 04:00');
  check('CAP-005', "programme de l'après-midi", "programme de l'après-midi", language: 'fr');
  check('CAP-006', 'call 10:01', 'call', due: '2026-12-02 10:01');
  check(
    'CAP-006',
    'déjeuner ce midi',
    'déjeuner',
    language: 'fr',
    due: '2026-12-03 12:00',
    now: DateTime.utc(2026, 12, 3, 0, 30),
  );
  check('CAP-006', 'dinner at 8 with mum evening tomorrow', 'dinner with mum', due: '2026-12-03 20:00');
  check('CAP-006', 'dinner at 8 with evening guests tomorrow', 'dinner with evening guests', due: '2026-12-03 08:00');
  // The quarter before midnight belongs to the evening that is named.
  check('CAP-005', 'appeler minuit moins le quart', 'appeler', language: 'fr', due: '2026-12-02 23:45');
  check('CAP-005', 'appeler demain à minuit moins le quart', 'appeler', language: 'fr', due: '2026-12-03 23:45');
  check('CAP-005', 'appeler ce soir minuit moins le quart', 'appeler', language: 'fr', due: '2026-12-02 23:45');
  check('CAP-005', 'appeler demain 0h moins le quart', 'appeler', language: 'fr', due: '2026-12-03 23:45');
  check('CAP-005', 'call at 03:30', 'call', due: '2026-12-03 03:30');
  check('CAP-005', 'appeler 8h30 et quart', 'appeler 8h30 et quart', language: 'fr');
  check('CAP-005', 'lunch tomorrow noon', 'lunch', due: '2026-12-03 12:00');
  check('CAP-005', 'book a 5pm slot', 'book a slot', due: '2026-12-02 17:00');
  check('CAP-005', 'call 9:60pm', 'call 9:60pm');
  check('CAP-003', 'call on next friday', 'call', due: '2026-12-11');
  check('CAP-004', 'visit in 2 weeks', 'visit', due: '2026-12-16');
  check('CAP-004', 'visite dans 1 semaine', 'visite', language: 'fr', due: '2026-12-09');
  check('CAP-004', 'dentist dec 15, 2026', 'dentist', due: '2026-12-15');
  // No Friday the 12th comes within two months: with "th", or in French, the number counts, and else only the Friday.
  check('CAP-004', 'dentist friday 12', 'dentist 12', due: '2026-12-04');
  check('CAP-004', 'dentist on friday 12th', 'dentist', due: '2026-12-12');
  check('CAP-004', 'dentiste vendredi 12', 'dentiste', language: 'fr', due: '2026-12-12');
  check('CAP-004', 'acheter vendredi 12 baguettes', 'acheter 12 baguettes', language: 'fr', due: '2026-12-04');
  check('CAP-004', 'dentist friday 11st', 'dentist 11st', due: '2026-12-04');
  check('CAP-004', 'réunion mercredi 2', 'réunion', language: 'fr', due: '2026-12-02');
  check('CAP-004', 'réunion le 2', 'réunion', language: 'fr', due: '2026-12-02');
  check('CAP-003', 'lunch next Sun', 'lunch next Sun');
  check('CAP-003', 'lunch next sun', 'lunch', due: '2026-12-13');
  check('CAP-004', 'x du 5 au 5 août', 'x du 5 au 5 août', language: 'fr', due: '2027-08-05');
  check('CAP-006', 'call friday 9:00', 'call', due: '2026-12-04 09:00', now: DateTime.utc(2026, 12, 3, 0, 30));
  check('CAP-003', 'a tonight show', 'a show', due: '2026-12-02 20:00');
  check('CAP-008', 'dîner 8h dem soir', 'dîner dem soir', due: '2026-12-03 08:00');
  // As it is today: a range that runs backwards is due on its last day. The user has not decided it (plan, "Needs input").
  check('CAP-004', 'x du 9 au 5 août', 'x du 9 au', language: 'fr', due: '2027-08-05');
  // A range whose first day does not exist is none; its last day is a date of its own.
  check('CAP-004', 'x du 0 au 5 août', 'x du 0 au', language: 'fr', due: '2027-08-05');
  check('CAP-004', 'from next friday to monday', 'from next friday to monday', due: '2026-12-11');

  test('CAP-003: an estimate lasts from a minute to a day, and a reminder comes up to 28 days before', () {
    for (final (written, minutes) in [('1m', 1), ('1h05', 65), ('1h59', 119), ('24h', 1440), ('1440m', 1440)]) {
      final draft = parse('x ~$written');
      expect((draft.title, draft.estimate), ('x', minutes), reason: written);
    }
    for (final text in ['x ~0m', 'x ~1h60', 'x ~24h01', 'x ~1441m', 'x ~25h']) {
      expect((parse(text).title, parse(text).estimate), (text, null), reason: text);
    }
    expect(parse('x friday ^2h ^28d').reminders, [-120, -28 * 1440]);
    for (final written in ['^673h', '^40321m']) {
      expect(parse('x friday $written').title, 'x $written');
    }
  });

  test('CAP-005: "in N minutes" is rounded up to the minute', () {
    final draft = parse('tea in 5 min', now: DateTime.utc(2026, 12, 2, 10, 0, 1));
    expect((date(draft), time(draft)), ('2026-12-02', '10:06'));
  });

  test('CAP-005: "in 2 hours" counts elapsed time over a clock change', () {
    final draft = parse('call in 2 hours', now: DateTime.utc(2027, 3, 28, 1, 30));
    expect((date(draft), time(draft)), ('2027-03-28', '04:30'));
  });

  test('CAP-004: next week starts on the day of the setting', () {
    for (final (day, due) in [('week', '06'), ('sunday', '06'), ('monday', '07'), ('saturday', '12')]) {
      final draft = parse('plan next $day', settings: const QuickAddSettings(weekStart: DateTime.sunday));
      expect(date(draft), '2026-12-$due', reason: day);
    }
  });

  test('CAP-003, CAP-004, CAP-005: every other word of the tables', () {
    for (final (language, input, due) in [
      ('en', 'today', '2026-12-02'),
      ('en', 'tod', '2026-12-02'),
      ('en', 'tomorrow', '2026-12-03'),
      ('en', 'tmr', '2026-12-03'),
      ('en', 'day after tomorrow', '2026-12-04'),
      ('en', 'in 1 day', '2026-12-03'),
      ('en', 'in 2 months', '2027-02-02'),
      ('en', 'tuesday 22nd', '2026-12-22'),
      ('en', 'thursday the 3rd', '2026-12-03'),
      ('fr', "aujourd'hui", '2026-12-02'),
      ('fr', 'auj', '2026-12-02'),
      ('fr', 'demain', '2026-12-03'),
      ('fr', 'dem', '2026-12-03'),
      ('fr', 'après-demain', '2026-12-04'),
      ('fr', 'dans 2 jours', '2026-12-04'),
      ('fr', 'dans 1 mois', '2027-01-02'),
      ('fr', 'vers 3pm', '2026-12-02 15:00'),
    ]) {
      final draft = parse('x $input', language: language);
      expect((draft.title, [date(draft), time(draft)].nonNulls.join(' ')), ('x', due), reason: input);
    }
    for (final (input, due) in [
      ('from midnight to 6am', '2026-12-03 00:00'),
      ('from 2pm till 4pm', '2026-12-02 14:00'),
    ]) {
      final draft = parse('x $input');
      expect((draft.title, '${date(draft)} ${time(draft)}'), ('x $input', due), reason: input);
    }
    for (final level in NagLevel.values) {
      final draft = parse('x !${level.name}', settings: const QuickAddSettings(defaultLevel: NagLevel.whisper));
      expect((draft.title, draft.level), ('x', level));
    }
  });

  test('CAP-004: a day carries its own ordinal ending or none', () {
    const own = {1: 'st', 2: 'nd', 3: 'rd', 21: 'st', 22: 'nd', 23: 'rd', 31: 'st'};
    for (var day = 1; day <= 31; day++) {
      for (final ending in ['st', 'nd', 'rd', 'th']) {
        final right = ending == (own[day] ?? 'th');
        final draft = parse('x jan $day$ending');
        expect(draft.dueDate, right ? DateTime.utc(2027, 1, day) : null, reason: '$day$ending');
      }
    }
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

  test('CAP-013: a 200-character text parses in 5 ms at the median and 20 ms at the 99th percentile, here if not on a phone', () {
    final inputs = [for (final row in rows) row['input']!.padRight(200, ' word')];
    expect(inputs.length, greaterThan(100)); // fewer have no 99th percentile
    final fastest = List.filled(inputs.length, const Duration(days: 1));
    // The fastest of five rounds: what else the machine does is not the parser's time.
    for (var round = 0; round < 5; round++) {
      for (final (index, input) in inputs.indexed) {
        final watch = Stopwatch()..start();
        parse(input);
        if (watch.elapsed < fastest[index]) fastest[index] = watch.elapsed;
      }
    }
    fastest.sort();
    expect(fastest[inputs.length ~/ 2], lessThan(const Duration(milliseconds: 5)));
    expect(fastest[(inputs.length * 0.99).ceil() - 1], lessThan(const Duration(milliseconds: 20)));
  });

  test('CAP-003: a name that is too long or blank stays in the title, and one with blanks around it is trimmed', () {
    final long = 'x' * 81;
    expect([parse('buy #$long').project, parse('buy #$long').title], [null, 'buy #$long']);
    expect(parse('buy @${'x' * 41}').tags, isEmpty);
    expect(parse('buy #" "').project, isNull);
    expect(parse('buy #" the garden "').project, 'the garden');
  });
}
