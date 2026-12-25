/// Keys for manual order (DAT-009). They sort by code unit, as SQLite's BINARY collation and [String.compareTo] do.
///
/// A key is a whole number and, only where a row was put between two others, a fraction. The first character of the
/// number tells how many digits follow: `a` one, `b` two and so on, and downwards from `Z` for the numbers before `a0`.
/// Rows added at an end therefore count up or down and their keys stay short.
library;

const _digits = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
const _zero = '0', _last = 'z';
final _lowest = 'A${_zero * 26}', _highest = 'z${_last * 26}';

/// A key strictly between [before] and [after]; null stands for the start or the end of the table.
String keyBetween(String? before, String? after) {
  if (before != null) _check(before);
  if (after != null) _check(after);
  if (before == null) {
    if (after == null) return 'a$_zero';
    final number = _numberOf(after);
    if (number.length < after.length) return number;
    // Below the lowest number, only its own fractions are left. Unreachable by hand: 62^26 rows at the top.
    return number == _lowest ? throw ArgumentError.value(after, 'after', 'nothing fits before it') : _step(number, -1);
  }
  final number = _numberOf(before), fraction = before.substring(number.length);
  if (after == null) return number == _highest ? number + _middle(fraction, null) : _step(number, 1);
  if (before.compareTo(after) >= 0) throw ArgumentError.value(after, 'after', 'must come after $before');
  final numberAfter = _numberOf(after);
  if (number == numberAfter) return number + _middle(fraction, after.substring(number.length));
  final next = _step(number, 1);
  return next.compareTo(after) < 0 ? next : number + _middle(fraction, null);
}

/// The keys to write when the row at [from] of a list is dropped so that it then stands at [to]; [keys] are those of the
/// list as it is shown. Only that row gets one, unless its new neighbours have equal keys: then the equal rows after it do
/// too (DAT-009), because nothing fits between them.
Map<int, String> keysAfterMove(List<String> keys, int from, int to) {
  if (from == to) return const {};
  final others = [
    for (var row = 0; row < keys.length; row++)
      if (row != from) row,
  ];
  final before = to == 0 ? null : keys[others[to - 1]];
  final equal = [for (final row in others.skip(to).takeWhile((row) => keys[row] == before)) row];
  final next = to + equal.length;
  final after = next == others.length ? null : keys[others[next]];
  final written = <int, String>{};
  var last = before;
  for (final row in [from, ...equal]) {
    last = written[row] = keyBetween(last, after);
  }
  return written;
}

void _check(String key) {
  final sound =
      RegExp(r'^[A-Za-z][0-9A-Za-z]+$').hasMatch(key) &&
      key.length >= _lengthOf(key) &&
      (key.length == _lengthOf(key) || !key.endsWith(_zero));
  if (!sound) throw ArgumentError.value(key, 'key', 'not a sort key');
}

/// The length of the number at the start of [key], its first character included.
int _lengthOf(String key) {
  final head = key.codeUnitAt(0);
  return head >= 0x61 ? head - 0x61 + 2 : 0x5a - head + 2;
}

String _numberOf(String key) => key.substring(0, _lengthOf(key));

/// The number after ([by] 1) or before ([by] -1) [number].
String _step(String number, int by) {
  final digits = number.substring(1).split('');
  final (full, empty) = by > 0 ? (_last, _zero) : (_zero, _last);
  var at = digits.length - 1;
  while (at >= 0 && digits[at] == full) {
    digits[at--] = empty;
  }
  if (at >= 0) {
    digits[at] = _digits[_digits.indexOf(digits[at]) + by];
    return number[0] + digits.join();
  }
  final head = switch (number[0]) {
    'Z' when by > 0 => 'a',
    'a' when by < 0 => 'Z',
    final head => String.fromCharCode(head.codeUnitAt(0) + by),
  };
  return head + empty * (_lengthOf(head) - 1);
}

/// A fraction strictly between [low] and [high]; null for [high] means that nothing limits it.
String _middle(String low, String? high) {
  if (high != null) {
    var same = 0;
    while (same < high.length && (same < low.length ? low[same] : _zero) == high[same]) {
      same++;
    }
    if (same > 0) {
      final rest = same < low.length ? low.substring(same) : '';
      return high.substring(0, same) + _middle(rest, high.substring(same));
    }
  }
  final from = low.isEmpty ? 0 : _digits.indexOf(low[0]);
  final to = high == null ? _digits.length : _digits.indexOf(high[0]);
  if (to - from > 1) return _digits[(from + to) ~/ 2];
  if (high != null && high.length > 1) return high[0];
  return _digits[from] + _middle(low.isEmpty ? '' : low.substring(1), null);
}
