import 'package:recurrence_spike/recurrence_spike.dart';
import 'package:test/test.dart';

import 'corpus.dart';
import 'invalid_rules.dart';

Matcher rejects(String property) =>
    throwsA(isA<InvalidRuleException>().having((e) => e.property, 'property', property));

void main() {
  group('accepted', () {
    for (final rule in {
      ...readCorpus().map((row) => row['rule']!),
      'FREQ=DAILY;INTERVAL=1',
      'FREQ=WEEKLY;INTERVAL=999',
      'BYDAY=MO;FREQ=WEEKLY',
    }) {
      test(rule, () => Rule.parse(rule));
    }
  });

  group('rejected, naming the property', () {
    invalidRules.forEach((rule, property) {
      test('"$rule" names "$property"', () => expect(() => Rule.parse(rule), rejects(property)));
    });
  });

  test('after_completion mode allows only FREQ and INTERVAL (REC-004)', () {
    Rule.parse('FREQ=DAILY;INTERVAL=3', afterCompletion: true);
    for (final (rule, property) in const [
      ('FREQ=WEEKLY;BYDAY=MO', 'BYDAY'),
      ('FREQ=MONTHLY;BYMONTHDAY=1', 'BYMONTHDAY'),
      ('FREQ=DAILY;COUNT=3', 'COUNT'),
      ('FREQ=DAILY;UNTIL=20261205', 'UNTIL'),
    ]) {
      expect(() => Rule.parse(rule, afterCompletion: true), rejects(property));
    }
  });
}
