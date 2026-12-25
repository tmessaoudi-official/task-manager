import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nagdone/domain/sort_key.dart';

void main() {
  void expectBetween(String? before, String key, String? after) {
    expect(key, matches(r'^[0-9A-Za-z]+$'));
    if (before != null) expect(key.compareTo(before), greaterThan(0), reason: '$key after $before');
    if (after != null) expect(key.compareTo(after), lessThan(0), reason: '$key before $after');
  }

  test('DAT-009: a key fits between any two neighbours, after many moves in random places', () {
    final random = Random(1);
    final keys = <String>[];
    for (var i = 0; i < 20000; i++) {
      final at = random.nextInt(keys.length + 1);
      final before = at == 0 ? null : keys[at - 1], after = at == keys.length ? null : keys[at];
      final key = keyBetween(before, after);
      expectBetween(before, key, after);
      keys.insert(at, key);
    }
    expect(keys.map((key) => key.length).reduce(max), lessThanOrEqualTo(64));
  });

  for (final (place, next) in <(String, (String?, String?) Function(String))>[
    ('the top', (key) => (null, key)),
    ('the bottom', (key) => (key, null)),
  ]) {
    test('DAT-009: 100,000 insertions at $place keep the keys short', () {
      var key = keyBetween(null, null);
      for (var i = 0; i < 100000; i++) {
        final (before, after) = next(key);
        final inserted = keyBetween(before, after);
        expectBetween(before, inserted, after);
        expect(inserted.length, lessThanOrEqualTo(8));
        key = inserted;
      }
    });
  }

  test('DAT-009: 300 insertions at one place, always below the same row, stay within 64 characters', () {
    final first = keyBetween(null, null);
    var after = keyBetween(first, null);
    for (var i = 0; i < 300; i++) {
      final key = keyBetween(first, after);
      expectBetween(first, key, after);
      after = key;
    }
    expect(after.length, lessThanOrEqualTo(64));
  });

  test('DAT-009: the keys are these, for saved rows keep the ones they have', () {
    for (final (before, after, key) in [
      (null, null, 'a0'),
      (null, 'a0', 'Zz'),
      ('Zz', null, 'a0'),
      ('a0', null, 'a1'),
      ('az', null, 'b00'),
      (null, 'b00', 'az'),
      (null, 'Z0', 'Yzz'),
      ('bzz', null, 'c000'),
      ('a0', 'a1', 'a0V'),
      ('a0', 'a02', 'a01'),
      ('a0', 'a011', 'a01'),
      ('a0', 'a012', 'a01'),
      ('a05', 'a063', 'a06'),
      ('a0', 'a01', 'a00V'),
      ('a0z', 'a1', 'a0zV'),
      ('Zz', 'a0', 'ZzV'),
    ]) {
      expect(keyBetween(before, after), key, reason: '$before, $after');
    }
  });

  group('DAT-009: a row moved within its list', () {
    /// The keys of the list after the move, with the rows written, as the database would hold them.
    (String, Map<int, String>) moved(List<String> keys, int from, int to) {
      final written = keysAfterMove(keys, from, to);
      final after = [for (final (row, key) in keys.indexed) (key: written[row] ?? key, row: row)]
        ..sort((a, b) => a.key != b.key ? a.key.compareTo(b.key) : a.row.compareTo(b.row));
      return (after.map((row) => row.row).join(), written);
    }

    test('writes that row only, up and down, to both ends', () {
      const keys = ['a0', 'a1', 'a2', 'a3'];
      for (final (from, to, order) in [(2, 0, '2013'), (0, 3, '1230'), (3, 1, '0312'), (0, 1, '1023')]) {
        final (after, written) = moved(keys, from, to);
        expect((after, written.keys.join()), (order, '$from'), reason: '$from to $to');
      }
      expect(keysAfterMove(keys, 2, 2), isEmpty);
    });

    test('between two equal keys gives the equal rows after it new ones, and no others', () {
      final (after, written) = moved(['a0', 'a1', 'a1', 'a1', 'a2'], 4, 2);
      expect((after, written.keys.join()), ('01423', '423'));
    });

    test('below equal keys writes that row only', () {
      final (after, written) = moved(['a1', 'a1', 'a2', 'a3'], 3, 2);
      expect((after, written.keys.join()), ('0132', '3'));
    });

    test('puts it where it was dropped, whatever keys are equal', () {
      final random = Random(5);
      for (var round = 0; round < 3000; round++) {
        final keys = [for (var i = 0; i < 2 + random.nextInt(7); i++) 'a${random.nextInt(4)}']..sort();
        final from = random.nextInt(keys.length), to = random.nextInt(keys.length);
        final order = [for (var i = 0; i < keys.length; i++) '$i'];
        order.insert(to, order.removeAt(from));
        final (after, written) = moved(keys, from, to);
        expect(after, order.join(), reason: '$keys $from to $to: $written');
        for (final row in written.keys.where((row) => row != from)) {
          expect(keys.where((key) => key == keys[row]).length, greaterThan(1), reason: '$keys: $row was rewritten');
        }
      }
    });
  });

  test('DAT-009: equal or swapped neighbours and foreign characters are refused', () {
    final key = keyBetween(null, null);
    final later = keyBetween(key, null);
    // A RangeError is an ArgumentError too, so the name tells a refusal from a crash.
    Matcher refuses(String name) => throwsA(isA<ArgumentError>().having((error) => error.name, 'name', name));
    expect(() => keyBetween(key, key), refuses('after'));
    expect(() => keyBetween(later, key), refuses('after'));
    for (final wrong in ['', 'é', 'a-b']) {
      expect(() => keyBetween(wrong, null), refuses('key'), reason: wrong);
    }
  });
}
