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
