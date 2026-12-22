/// A rule outside the subset of REC-002. [property] names the part at fault.
class InvalidRuleException implements Exception {
  InvalidRuleException(this.property, this.reason);

  final String property;
  final String reason;

  @override
  String toString() => 'InvalidRuleException: $property: $reason';
}

enum Frequency { daily, weekly, monthly, yearly }

/// One entry of BYDAY: a weekday (Monday is 1) with an optional ordinal of 1 to 4 or -1.
typedef WeekdayEntry = ({int weekday, int? ordinal});

/// A validated rule of REC-002.
class Rule {
  const Rule({
    required this.frequency,
    this.interval = 1,
    this.byDay = const [],
    this.byMonthDay = const [],
    this.until,
    this.count,
  });

  /// Parses and validates [text]. With [afterCompletion], only FREQ and INTERVAL are accepted (REC-004).
  factory Rule.parse(String text, {bool afterCompletion = false}) {
    final parts = <String, String>{};
    for (final part in text.split(';')) {
      final split = part.indexOf('=');
      final name = split < 0 ? part : part.substring(0, split);
      if (split < 0) {
        throw InvalidRuleException(text.isEmpty ? 'FREQ' : name, 'has no value');
      }
      if (!_allowed.contains(name)) throw InvalidRuleException(name, 'is not supported');
      if (afterCompletion && name != 'FREQ' && name != 'INTERVAL') {
        throw InvalidRuleException(name, 'is not allowed when counting from the completion');
      }
      if (parts.containsKey(name)) throw InvalidRuleException(name, 'appears twice');
      parts[name] = part.substring(split + 1);
    }

    /// Applies [read] to the value of [name]; null means that the value is wrong.
    T? value<T>(String name, T? Function(String text) read) {
      final text = parts[name];
      if (text == null) return null;
      return read(text) ?? (throw InvalidRuleException(name, 'cannot be "$text"'));
    }

    final frequency = value('FREQ', (text) => _frequencies[text]);
    if (frequency == null) throw InvalidRuleException('FREQ', 'is missing');
    if (parts.containsKey('UNTIL') && parts.containsKey('COUNT')) {
      throw InvalidRuleException('COUNT', 'cannot be combined with UNTIL');
    }
    if (frequency == Frequency.weekly && parts.containsKey('BYMONTHDAY')) {
      throw InvalidRuleException('BYMONTHDAY', 'cannot be combined with FREQ=WEEKLY');
    }
    return Rule(
      frequency: frequency,
      interval: value('INTERVAL', (text) => _integer(text, 999)) ?? 1,
      byDay:
          value('BYDAY', (text) => _list(text, (e) => _weekday(e, ordinals: frequency == Frequency.monthly))) ??
          const [],
      byMonthDay: value('BYMONTHDAY', (text) => _list(text, (e) => e == '-1' ? -1 : _integer(e, 31))) ?? const [],
      until: value('UNTIL', _date),
      count: value('COUNT', (text) => _integer(text)),
    );
  }

  static const _allowed = {'FREQ', 'INTERVAL', 'BYDAY', 'BYMONTHDAY', 'UNTIL', 'COUNT'};
  static const _frequencies = {
    'DAILY': Frequency.daily,
    'WEEKLY': Frequency.weekly,
    'MONTHLY': Frequency.monthly,
    'YEARLY': Frequency.yearly,
  };
  static const _weekdays = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  /// A positive integer without sign or leading zero, up to [max].
  static int? _integer(String text, [int? max]) {
    final number = RegExp(r'^[1-9][0-9]*$').hasMatch(text) ? int.tryParse(text) : null;
    return number == null || (max != null && number > max) ? null : number;
  }

  static WeekdayEntry? _weekday(String text, {required bool ordinals}) {
    final match = RegExp(r'^(-1|[1-4])?([A-Z]{2})$').firstMatch(text);
    if (match == null || (match[1] != null && !ordinals)) return null;
    final index = _weekdays.indexOf(match[2]!);
    if (index < 0) return null;
    return (weekday: index + 1, ordinal: match[1] == null ? null : int.parse(match[1]!));
  }

  static List<T>? _list<T>(String text, T? Function(String entry) read) {
    final values = [for (final entry in text.split(',')) ?read(entry)];
    return values.length == text.split(',').length ? values : null;
  }

  static DateTime? _date(String text) {
    if (!RegExp(r'^[0-9]{8}$').hasMatch(text)) return null;
    final date = DateTime.utc(
      int.parse(text.substring(0, 4)),
      int.parse(text.substring(4, 6)),
      int.parse(text.substring(6)),
    );
    // DateTime moves 30 February to March; such a date is not valid.
    return date.month == int.parse(text.substring(4, 6)) ? date : null;
  }

  final Frequency frequency;
  final int interval;
  final List<WeekdayEntry> byDay;
  final List<int> byMonthDay;

  /// Midnight (as a UTC [DateTime]) of the last day that can have an occurrence.
  final DateTime? until;
  final int? count;
}
