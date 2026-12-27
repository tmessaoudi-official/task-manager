import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/pasted_text.dart';

void main() {
  test('CAP-014: a text of one line asks nothing', () {
    for (final text in ['call Sam', 'call Sam\n', '\n\n call Sam \r\n', '']) {
      expect(PastedText(text).hasSeveralLines, isFalse, reason: text);
    }
    expect(PastedText('a\nb').hasSeveralLines, isTrue);
  });

  test('CAP-014: one item per line skips lines that are empty', () {
    expect(PastedText('milk\r\n\r\n  bread tomorrow \n \u00a0\neggs').lines, ['milk', 'bread tomorrow', 'eggs']);
  });

  test('CAP-014: one item takes the first line, and the rest with its empty lines as the body', () {
    final text = PastedText('\nTrip\r\n\r\n- tent\r\n  - pegs\r\n\r\nBook the ferry\n\n');
    expect(text.firstLine, 'Trip');
    expect(text.rest, '- tent\n  - pegs\n\nBook the ferry');
    expect(PastedText('Trip\ntent\npegs').rest, 'tent\npegs');
  });

  test('CAP-014: fifty lines can be saved, one more cannot', () {
    expect(PastedText(List.filled(50, 'a').join('\n\n')).isTooLong, isFalse);
    expect(PastedText(List.filled(51, 'a').join('\n')).isTooLong, isTrue);
  });

  test('CAP-014: a rest of 100,000 characters can be saved, one more cannot', () {
    expect(PastedText('Trip\n${'x' * 100000}').isRestTooLong, isFalse);
    expect(PastedText('Trip\n${'x' * 100001}').isRestTooLong, isTrue);
  });
}
