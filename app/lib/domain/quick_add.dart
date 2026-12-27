import 'package:timezone/timezone.dart';

import 'nag_plan.dart';
import 'names.dart';
import 'zone.dart';

enum Language { en, fr }

/// The settings that the parser reads (section 2.3 of the spec); clock times are minutes after midnight.
class QuickAddSettings {
  const QuickAddSettings({
    this.dayStart = 0,
    this.weekStart = DateTime.monday,
    this.morning = 9 * 60,
    this.afternoon = 14 * 60,
    this.evening = 18 * 60,
    this.night = 20 * 60,
    this.defaultLevel = NagLevel.nudge,
    this.autoReminderTimed = true,
  });

  final int dayStart, weekStart, morning, afternoon, evening, night;
  final NagLevel defaultLevel;
  final bool autoReminderTimed;
}

enum TokenKind { project, tag, priority, level, estimate, reminder, when }

/// A recognised token and its place in the text, for the chips of CAP-011. The words between [start] and [end] become
/// plain text again when a backslash is written at [start].
class Token {
  const Token(this.kind, this.start, this.end);

  final TokenKind kind;
  final int start, end;
}

/// Why a title cannot be saved (CAP-010).
enum TitleProblem { empty, tooLong }

/// What one line of text says (CAP-002).
class Draft {
  const Draft({
    required this.title,
    required this.isNote,
    required this.tokens,
    required this.tags,
    required this.reminders,
    required this.priority,
    required this.reminderNeedsDate,
    this.project,
    this.level,
    this.estimate,
    this.dueDate,
    this.dueMinute,
    this.weekdayDiffers = false,
  });

  final String title;

  /// Counted as the database counts, which knows no half of a surrogate pair.
  TitleProblem? get titleProblem => title.isEmpty
      ? TitleProblem.empty
      : title.runes.length > maxTitle
      ? TitleProblem.tooLong
      : null;
  final bool isNote;
  final List<Token> tokens;
  final List<String> tags;

  /// Minutes relative to the due time: 0 is the automatic reminder (REM-004).
  final List<int> reminders;
  final int priority;

  /// A `^` token stayed text because nothing is due (CAP-003).
  final bool reminderNeedsDate;
  final String? project;

  /// Null for a note.
  final NagLevel? level;

  /// In minutes.
  final int? estimate;

  /// Midnight UTC of the calendar date; [dueMinute] is null when the task is due all day.
  final DateTime? dueDate;
  final int? dueMinute;

  /// The weekday written before the date is not the one it falls on (CAP-004).
  final bool weekdayDiffers;
}

/// Reads one line of quick-add text (CAP-002 to CAP-010). Pure: the same input gives the same draft.
///
/// Recurrence arrives with M2 and Moments with M4; until then their words stay in the title.
Draft parseQuickAdd(
  String text, {
  required DateTime now,
  required Location zone,
  required Language language,
  QuickAddSettings settings = const QuickAddSettings(),
}) => _Parser(_Folded(text), now, zone, language, settings).parse();

/// Reads one of several pasted lines (CAP-014): one that would be left without a title keeps its own words, as a plain task.
Draft parsePastedLine(
  String line, {
  required DateTime now,
  required Location zone,
  required Language language,
  QuickAddSettings settings = const QuickAddSettings(),
}) {
  final draft = parseQuickAdd(line, now: now, zone: zone, language: language, settings: settings);
  if (draft.title.isNotEmpty) return draft;
  return Draft(
    title: line.trim().replaceAll(RegExp(r'\s+'), ' '),
    isNote: false,
    tokens: const [],
    tags: const [],
    reminders: const [],
    priority: 4,
    reminderNeedsDate: false,
    level: settings.defaultLevel,
  );
}

/// The text in lower case without accents, and the place of each of its characters in the original.
class _Folded {
  _Folded(this.original) {
    final out = StringBuffer();
    for (var i = 0; i < original.length; i++) {
      final unit = original.codeUnitAt(i);
      if (unit >= 0x300 && unit < 0x370) continue; // an accent written as a character of its own
      final lower = original[i].toLowerCase();
      final at = _accented.indexOf(lower);
      out.write(at >= 0 ? _plain[at] : (lower.length == 1 ? lower : original[i]));
      _places.add(i);
    }
    _places.add(original.length);
    text = out.toString();
  }

  // The accents of French, then the spaces and the apostrophe that keyboards and web pages put in place of plain ones.
  static const _accented = 'àâäçéèêëîïôöùûüÿ\u00a0\u202f\u2019';
  static const _plain = "aaaceeeeiioouuuy  '";

  final String original;
  final _places = <int>[];
  late final String text;

  int place(int index) => _places[index];
  String slice(int start, int end) => original.substring(place(start), place(end));
}

/// The part of a date and time that one token states.
class _When {
  const _When({
    this.date,
    this.minute,
    this.named = false,
    this.today = false,
    this.midnight = false,
    this.nightAfter = false,
    this.weekdayDiffers = false,
    this.part,
    this.clock,
    this.stays = false,
    this.doubt,
  });

  final DateTime? date;
  final int? minute;

  /// A weekday, or a day and a month: what "on" and "le" stand before.
  final bool named;

  /// `today` and `tonight`, which between midnight and the start of the day mean the next such time (CAP-006).
  final bool today;
  final bool midnight;

  /// Said with "evening" or "tonight" but after midnight, so one day later (CAP-005).
  final bool nightAfter;

  /// Written after a weekday on which the date does not fall.
  final bool weekdayDiffers;

  /// The part of the day that gave [minute], when no clock time is written with it.
  final _Part? part;

  /// The clock time that gave [minute], when no part of the day is written with it.
  final _Clock? clock;

  /// The words of a range: they give the due and stay in the title.
  final bool stays;
  final _Doubt? doubt;
}

/// A form with an everyday second meaning: what stands beside it must settle that it is a date or a time (CAP-003).
enum _Doubt {
  /// "at 3", "le 15", "lundi 14": or a price, a street number, a number of guests.
  count,

  /// "1/2": or a half.
  fraction,

  /// "24/7": or all the time.
  always,

  /// "jeu", "sun": or a game, the sun.
  word,

  /// "2h", "8 heures": or how long it takes.
  length,
}

/// A clock time as written.
class _Clock {
  const _Clock(this.minute, {this.half = false, this.asked = false, this.midnight = false, this.doubt});

  final int minute;

  /// Written with am or pm, or as a word, so that a part of the day does not change it.
  final bool half;

  /// Written after "at" as a bare hour or as H:MM, where 1 to 6 means the afternoon.
  final bool asked;
  final bool midnight;
  final _Doubt? doubt;

  int get plain => asked && minute >= 60 && minute < 7 * 60 ? minute + 12 * 60 : minute;
}

enum _Part { morning, afternoon, evening, night }

/// A part of the day as written; [today] with "this", "ce" and in "tonight".
typedef _PartWord = ({_Part part, bool today});

typedef _Match = ({int end, Object value});

/// A candidate in folded text, with what it means.
typedef _Found = ({TokenKind kind, int start, int end, Object value});

class _Parser {
  _Parser(this.source, this.now, this.zone, this.language, this.settings)
    : today = logicalDay(now, zone, dayStart: settings.dayStart);

  final _Folded source;
  final DateTime now;
  final Location zone;
  final Language language;
  final QuickAddSettings settings;
  final DateTime today;

  String get text => source.text;

  Draft parse() {
    final prefix = text.startsWith('//') ? 2 : null;
    final isNote = prefix != null;
    final escapedNote = text.startsWith(r'\//');
    final literals = [if (escapedNote) (0, 3)]; // text that no token may touch
    final dropped = [if (prefix != null) (0, prefix), if (escapedNote) (0, 1)]; // what does not reach the title
    final found = <_Found>[];

    for (var at = prefix ?? 0; at < text.length; at++) {
      if (at > (prefix ?? 0) && !_space.hasMatch(text[at - 1])) continue;
      if (literals.isNotEmpty && at < literals.last.$2) continue;
      if (text[at] == r'\') {
        final escaped = _tokensAt(at + 1, isNote);
        if (escaped.isEmpty) continue;
        literals.add((at, escaped.map((token) => token.end).reduce(_max)));
        dropped.add((at, at + 1));
      } else if (text[at] == '"') {
        final close = text.indexOf('"', at + 1);
        if (close < 0) continue;
        literals.add((at, close + 1));
        dropped.addAll([(at, at + 1), (close, close + 1)]);
      } else {
        found.addAll(_tokensAt(at, isNote));
      }
    }

    final all = [...found];
    found.removeWhere((token) => !_isSettled(token, all));

    // Where two overlap, the longest wins, then the leftmost (CAP-003).
    found.sort(
      (a, b) => a.end - a.start == b.end - b.start ? a.start - b.start : (b.end - b.start) - (a.end - a.start),
    );
    final tokens = <_Found>[];
    for (final token in found) {
      final free = literals.every((literal) => token.end <= literal.$1 || token.start >= literal.$2);
      if (free && tokens.every((other) => token.end <= other.start || token.start >= other.end)) tokens.add(token);
    }
    tokens.sort((a, b) => a.start - b.start);

    _Found? last(TokenKind kind, [bool Function(_When)? states]) =>
        tokens.where((token) => token.kind == kind && (states == null || states(token.value as _When))).lastOrNull;
    final date = last(TokenKind.when, (when) => when.date != null);
    // A time that is written wins over the usual hour of a part of the day (CAP-005).
    final time =
        last(TokenKind.when, (when) => when.minute != null && when.part == null) ??
        last(TokenKind.when, (when) => when.minute != null);
    var timeSaid = time?.value as _When?;
    // "Dinner at 8 with mum tomorrow evening": the part of that day says which 8 it is.
    final part = timeSaid?.clock == null ? null : last(TokenKind.when, (when) => when.part != null);
    final joins = part != null && _isBesideDate(part, tokens);
    if (joins) {
      final said = part.value as _When;
      timeSaid = _join((part: said.part!, today: said.today), timeSaid!.clock);
    }
    final hasDue = date != null || time != null;
    final project = last(TokenKind.project), priority = last(TokenKind.priority), level = last(TokenKind.level);
    final estimate = last(TokenKind.estimate);
    final taken = [
      for (final token in tokens)
        if (switch (token.kind) {
          TokenKind.tag => true,
          TokenKind.reminder => hasDue,
          _ => [date, time, if (joins) part, project, priority, level, estimate].contains(token),
        })
          token,
    ];
    final tags = <String, String>{}; // one tag whatever its case (TSK-006), as first written
    for (final token in taken.where((token) => token.kind == TokenKind.tag)) {
      tags.putIfAbsent((token.value as String).toLowerCase(), () => token.value as String);
    }
    final (dueDate, dueMinute) = _resolve(date?.value as _When?, timeSaid);

    return Draft(
      title: _title(dropped..addAll(taken.where((token) => !_staysInTitle(token)).map(_withSurroundings))),
      isNote: isNote,
      tokens: [for (final token in taken) Token(token.kind, source.place(token.start), source.place(token.end))],
      project: project?.value as String?,
      tags: [...tags.values],
      priority: priority?.value as int? ?? 4,
      level: isNote ? null : level?.value as NagLevel? ?? settings.defaultLevel,
      estimate: estimate?.value as int?,
      dueDate: dueDate,
      dueMinute: dueMinute,
      weekdayDiffers: (date?.value as _When?)?.weekdayDiffers ?? false,
      reminders: {
        if (dueMinute != null && settings.autoReminderTimed) 0,
        for (final token in taken)
          if (token.kind == TokenKind.reminder) -(token.value as int),
      }.toList(),
      reminderNeedsDate: !hasDue && last(TokenKind.reminder) != null,
    );
  }

  /// The due date and minute that the last date and the last time give together (CAP-006).
  (DateTime?, int?) _resolve(_When? date, _When? time) {
    final minute = time?.minute;
    if (minute == null) return (date?.date, null);
    final calendar = dateOf(toWall(now, zone));
    if (date == null || date.today && today != calendar) {
      final soon = toInstant(calendar.add(Duration(minutes: minute)), zone);
      return (soon.isBefore(now.add(const Duration(minutes: 1))) ? _plusDays(calendar, 1) : calendar, minute);
    }
    // Midnight is said of the night that ends the day.
    final nextDay = time!.nightAfter || time.midnight;
    return (_plusDays(date.date!, nextDay ? 1 : 0), minute);
  }

  bool _staysInTitle(_Found token) => switch (token.value) {
    _When(:final stays) => stays,
    _ => false,
  };

  /// Whether nothing beside [token] speaks for its everyday second meaning (CAP-003); [all] holds the candidates.
  bool _isSettled(_Found token, List<_Found> all) {
    final doubt = token.value is _When ? (token.value as _When).doubt : null;
    if (doubt == null) return true;
    final before = text.substring(0, token.start);
    final after = _next(token.end);
    final closed = after >= text.length || _punctuation.matchAsPrefix(text, token.end)!.end > token.end;
    bool follows(int at, [TokenKind? kind]) =>
        all.any((other) => other.start == at && (kind == null || other.kind == kind));
    final beyondLink = _linkWord.matchAsPrefix(text, after)?.end ?? after;
    return switch (doubt) {
      _Doubt.count =>
        closed ||
            before.trim().isEmpty ||
            follows(after) ||
            follows(beyondLink) ||
            _settling.matchAsPrefix(text, after) != null,
      _Doubt.fraction => closed || follows(after) || follows(beyondLink) || _link.hasMatch(before),
      _Doubt.always => follows(after, TokenKind.when) || _link.hasMatch(before),
      _Doubt.word =>
        !_article.hasMatch(before) &&
            (after >= text.length || follows(after, TokenKind.when) || _dateBefore(token, all)),
      _Doubt.length => _dateBefore(token, all),
    };
  }

  /// The start of the next word after a token that ends at [end].
  int _next(int end) => _afterGap(_punctuation.matchAsPrefix(text, end)!.end);

  bool _dateBefore(_Found token, List<_Found> all) => all.any(
    (other) => other.value is _When && (other.value as _When).date != null && _next(other.end) == token.start,
  );

  bool _isBesideDate(_Found part, List<_Found> tokens) =>
      (part.value as _When).date != null ||
      _dateBefore(part, tokens) ||
      tokens.any(
        (other) => other.start == _next(part.end) && other.value is _When && (other.value as _When).date != null,
      );

  /// The place of a token with the linking word before it and the punctuation after it.
  (int, int) _withSurroundings(_Found token) {
    var start = token.start;
    if (token.kind == TokenKind.when) {
      final link = _link.firstMatch(text.substring(0, start));
      final when = token.value as _When;
      final fits = switch (link?[2]) {
        'at' => when.minute != null,
        'a' => when.minute != null && _isPreposition(link!.end - link[0]!.length + link[1]!.length),
        'on' || 'this' || 'ce' => when.named,
        'le' => when.named || when.part != null,
        'by' || 'before' || 'pour' || 'avant' || "d'ici" => true,
        _ => false,
      };
      if (fits) start = link!.start + link[1]!.length;
    }
    return (start, _punctuation.matchAsPrefix(text, token.end)!.end);
  }

  String _title(List<(int, int)> dropped) {
    dropped.sort((a, b) => a.$1 - b.$1);
    final kept = StringBuffer();
    var at = 0;
    for (final (start, end) in dropped) {
      if (start > at) kept.write(source.slice(at, start));
      at = _max(at, end);
    }
    kept.write(source.slice(at, text.length));
    return kept.toString().replaceAll(_gap, ' ').trim();
  }

  /// Every token that starts at [at], a place after a space.
  List<_Found> _tokensAt(int at, bool isNote) {
    final tokens = <_Found>[];
    void add(TokenKind kind, _Match? match) {
      if (match != null) tokens.add((kind: kind, start: at, end: match.end, value: match.value));
    }

    if (at >= text.length) return tokens;
    if (_name.matchAsPrefix(text, at) case final match?) {
      // The name comes from the original text, with its capitals and accents.
      final quoted = match[2] != null;
      final name = source.slice(at + (quoted ? 2 : 1), match.end - (quoted ? 1 : 0));
      final isTag = match[1] == '@';
      if (nameFits(name, isTag: isTag) && !(isTag && quoted)) {
        add(isTag ? TokenKind.tag : TokenKind.project, (end: match.end, value: name.trim()));
      }
    }
    if (isNote) return tokens;
    add(TokenKind.priority, _read(at, _priority, (match) => int.parse(match[1]!)));
    add(TokenKind.level, _read(at, _level, (match) => NagLevel.values.byName(match[1]!)));
    if (_marks.matchAsPrefix(text, at) case final match?) {
      add(TokenKind.level, (end: match.end, value: match.end - at == 2 ? NagLevel.nag : NagLevel.alarm));
    }
    add(TokenKind.estimate, _read(at, _estimate, _estimateOf));
    add(TokenKind.reminder, _read(at, language == Language.en ? _reminderEn : _reminderFr, _reminderOf));

    // The language of the app first; the other one only for words that this one does not know (CAP-008).
    final own = _whensAt(at, language, own: true);
    final whens = own.isNotEmpty ? own : _whensAt(at, Language.values[1 - language.index], own: false);
    for (final when in whens) {
      add(TokenKind.when, when);
    }
    return tokens;
  }

  Object? _estimateOf(Match match) {
    final minutes = match[1] != null
        ? int.parse(match[1]!)
        : int.parse(match[2]!) * 60 + (match[3] == null ? 0 : int.parse(match[3]!));
    return minutes >= 1 && minutes <= 1440 && (match[3] == null || int.parse(match[3]!) < 60) ? minutes : null;
  }

  Object? _reminderOf(Match match) {
    final minutes =
        int.parse(match[1]!) *
        switch (match[2]) {
          'm' => 1,
          'h' => 60,
          _ => 1440,
        };
    return minutes <= 28 * 1440 ? minutes : null;
  }

  _Match? _read(int at, RegExp pattern, Object? Function(RegExpMatch) value) {
    final match = pattern.matchAsPrefix(text, at) as RegExpMatch?;
    if (match == null) return null;
    final read = value(match);
    return read == null ? null : (end: match.end, value: read);
  }

  /// Whether the "a" at [at] can be the French "à": written so, or typed without its accent in a French app.
  bool _isPreposition(int at) => language == Language.fr || source.slice(at, at + 1).toLowerCase() != 'a';

  Iterable<_Match> _whensAt(int at, Language spoken, {required bool own}) {
    final date = _dateAt(at, spoken, own);
    return [
      ?date,
      // "samedi 3 baguettes": without its number, when that says how many.
      ?_read(at, spoken == Language.en ? _weekdayEn : _weekdayFr, (match) => _weekdayOf(at, match, spoken, own)),
      if (date != null) ?_nightOf(date, spoken),
      ?_timeAt(at, spoken),
      ?_read(at, _thisNoon, (_) => _When(date: today, today: true, minute: 12 * 60)),
      ?_clockRangeAt(at),
      ?_dateRangeAt(at, spoken, own),
      ?_instantAt(at, spoken),
    ];
  }

  /// The first that [read] finds, in the language of the app and then in the other one (CAP-008).
  _Match? _inEither(_Match? Function(Language) read) => read(language) ?? read(Language.values[1 - language.index]);

  _Match? _timeAt(int at, Language spoken) {
    if (_partAt(at, spoken) case (:final end, value: final _PartWord part)) {
      final clock = _clockAt(_afterGap(end));
      return (end: clock?.end ?? end, value: _join(part, clock?.value as _Clock?));
    }
    final clock = _clockAt(at);
    if (clock == null) return null;
    final time = clock.value as _Clock, next = _afterGap(clock.end);
    // "8h du soir" in an English app: the clock is read in any language, so its part of the day is too.
    if (_inEither((spoken) => _partAt(next, spoken, afterClock: true)) case final part?) {
      return (end: part.end, value: _join(part.value as _PartWord, time));
    }
    // "8h demain soir": one token that gives the date and the time.
    if (_inEither((spoken) => _dateAt(next, spoken, spoken == language)) case final day?) {
      final after = _afterGap(day.end);
      if (_inEither((spoken) => _partAt(after, spoken, afterClock: true, afterDate: true)) case final part?) {
        return (end: part.end, value: _join(part.value as _PartWord, time, date: (day.value as _When).date));
      }
    }
    return (end: clock.end, value: _When(minute: time.plain, midnight: time.midnight, clock: time, doubt: time.doubt));
  }

  /// "Friday night", "tomorrow night at 8": "night" says something only beside its day.
  _Match? _nightOf(_Match date, Language spoken) {
    final night = _partAt(_afterGap(date.end), spoken, afterDate: true);
    if (night == null || (night.value as _PartWord).part != _Part.night) return null;
    final clock = _clockAt(_afterGap(night.end));
    return (
      end: clock?.end ?? night.end,
      value: _join(night.value as _PartWord, clock?.value as _Clock?, date: (date.value as _When).date),
    );
  }

  /// "De 14h à 16h", "from 2 to 4pm", "14h-16h": due at the first time.
  _Match? _clockRangeAt(int at) {
    final open = _rangeOpens.matchAsPrefix(text, at)?.end;
    final first = _edge.matchAsPrefix(text, open ?? at) as RegExpMatch?;
    if (first == null) return null;
    final between = (open == null ? _dash : _rangeTo).matchAsPrefix(text, first.end)?.end;
    final last = between == null ? null : _lastEdge.matchAsPrefix(text, between) as RegExpMatch?;
    if (last == null) return null;
    bool isWord(RegExpMatch edge) => edge.namedGroup('word') != null;
    bool isTime(RegExpMatch edge) => isWord(edge) || edge.namedGroup('form') != null || edge.namedGroup('half') != null;
    if (!isTime(first) && !isTime(last)) return null;
    final end = _edgeOf(last, last.namedGroup('half'), last.namedGroup('form'));
    var start = _edgeOf(
      first,
      first.namedGroup('half') ?? (isTime(first) ? null : last.namedGroup('half')),
      first.namedGroup('form') ?? last.namedGroup('form'),
    );
    if (start == null || end == null) return null;
    // "From 11 to 1pm" begins in the morning.
    if (!isTime(first) && start.half && start.minute > end.minute) start = _Clock(start.minute - 12 * 60, half: true);
    final short = open == null && (!isTime(first) || first.namedGroup('form') == 'h' && start.minute < 5 * 60);
    return (
      end: last.end,
      value: _When(
        minute: start.plain,
        midnight: start.midnight,
        clock: start,
        stays: true,
        doubt: short ? _Doubt.length : null,
      ),
    );
  }

  _Clock? _edgeOf(RegExpMatch edge, String? half, String? form) {
    if (edge.namedGroup('word') case final word?) {
      final midnight = word.startsWith('mi') && word.contains('n');
      return _Clock(midnight ? 0 : 12 * 60, half: true, midnight: midnight);
    }
    final hour = int.parse(edge.namedGroup('hour')!), minute = int.parse(edge.namedGroup('minute') ?? '0');
    if (half != null) return _halfOf(hour, minute, half);
    if (hour > 23 || minute > 59 || edge.namedGroup('form') == ':' && edge.namedGroup('minute') == null) return null;
    return _Clock(hour * 60 + minute, asked: form == ':' && !edge.namedGroup('hour')!.startsWith('0'));
  }

  /// "Du 3 au 17 août", "from monday to friday": due on the first day.
  _Match? _dateRangeAt(int at, Language spoken, bool own) {
    final open = _rangeOpens.matchAsPrefix(text, at)?.end;
    if (open == null) return null;
    final first = _dateAt(open, spoken, own), number = _dayNumber.matchAsPrefix(text, open);
    final between = _rangeTo.matchAsPrefix(text, first?.end ?? number?.end ?? open)?.end;
    if (between == null) return null;
    final last = _dateAt(between, spoken, own), lastNumber = _lastDayNumber.matchAsPrefix(text, between);
    final to = (last?.value as _When?)?.date;
    if (first != null) {
      final from = (first.value as _When).date!;
      if (to == null && lastNumber == null) return null;
      // "Du 1/12 au 5/12" on 2 December: the range has begun, and the next 1 December is a year away.
      final begun = to != null && from.difference(to).inDays > 300;
      return (end: last?.end ?? lastNumber!.end, value: _When(date: begun ? today : from, stays: true));
    }
    if (to == null || !(last!.value as _When).named) return null;
    final day = int.parse(number![1]!);
    if (day < 1 || day > to.day) return null;
    final from = DateTime.utc(to.year, to.month, day);
    return (end: last.end, value: _When(date: from.isBefore(today) ? today : from, stays: true));
  }

  /// The place after the spaces at [at], or the end of the text when there are none.
  int _afterGap(int at) => _gap.matchAsPrefix(text, at)?.end ?? text.length;

  int _usualHour(_Part part) => switch (part) {
    _Part.morning => settings.morning,
    _Part.afternoon => settings.afternoon,
    _Part.evening => settings.evening,
    _Part.night => settings.night,
  };

  /// A part of the day with its clock time, or with its usual hour when it has none.
  _When _join(_PartWord word, _Clock? clock, {DateTime? date}) {
    final part = word.part, day = word.today ? today : date;
    if (clock == null) return _When(date: day, today: word.today, minute: _usualHour(part), part: part);
    final late = part == _Part.evening || part == _Part.night;
    final hour = clock.minute ~/ 60;
    // "Tonight at 12" and "tonight 1:30" are said of the night that is coming, not of noon and the afternoon.
    final small = part == _Part.night && !clock.half && (hour == 12 || hour >= 1 && hour < 4);
    final afternoon = part != _Part.morning && !clock.half && !small && hour >= 1 && hour < 12;
    final minute = afternoon ? clock.minute + 12 * 60 : (small ? clock.minute % (12 * 60) : clock.minute);
    return _When(
      date: day,
      today: word.today,
      minute: minute,
      midnight: clock.midnight,
      nightAfter: small || late && (clock.midnight || minute < settings.dayStart),
    );
  }

  /// A part of the day at [at]. "Du matin" and "de l'après-midi" only follow a time, "night" only a date.
  _Match? _partAt(int at, Language spoken, {bool afterClock = false, bool afterDate = false}) =>
      _read(at, spoken == Language.en ? _partEn : _partFr, (match) {
        final article = match[1]?.trim(), word = match[2]!;
        final now = article == 'this' || article == 'ce' || article == 'cet';
        if ((article == 'du' || article == "de l'") && !afterClock) return null;
        final part = switch (word) {
          'morning' || 'matin' => _Part.morning,
          'evening' => _Part.evening,
          'soir' => now ? _Part.night : _Part.evening,
          'tonight' => _Part.night,
          'night' => afterDate ? _Part.night : null,
          _ => _Part.afternoon,
        };
        if (part == null || article != null && word.endsWith('night')) return null;
        return (part: part, today: now || word == 'tonight');
      });

  _Match? _clockAt(int at) =>
      _read(at, _halfClock, (match) {
        if (match[1] == 'a' && !_isPreposition(at)) return null;
        return _halfOf(int.parse(match[2]!), int.parse(match[3] ?? '0'), match[4]!);
      }) ??
      _plainClockAt(at);

  /// A time with am or pm, whose hours run from 1 to 12.
  _Clock? _halfOf(int hour, int minute, String half) => hour < 1 || hour > 12 || minute > 59
      ? null
      : _Clock((hour % 12 + (half.startsWith('p') ? 12 : 0)) * 60 + minute, half: true);

  _Match? _plainClockAt(int at) => _read(at, _clock, (match) {
    final link = match.namedGroup('link'), word = match.namedGroup('word');
    if (link == 'a' && !_isPreposition(at)) return null;
    final asked = link != null;
    final more = switch (match.namedGroup('more')) {
      null => 0,
      final more when more.startsWith('moins') => -15,
      final more => more.endsWith('quart') ? 15 : 30,
    };
    if (word != null) {
      final midnight = word == 'midnight' || word == 'minuit';
      return _Clock(((midnight ? 0 : 12 * 60) + more) % 1440, half: true, midnight: midnight && more >= 0);
    }
    final digits = match.namedGroup('hour')!, form = match.namedGroup('form'), minutes = match.namedGroup('minute');
    final hour = int.parse(digits), minute = int.parse(minutes ?? '0');
    if (minute > 59 || hour > 23 || more != 0 && (minutes != null || form == ':')) return null;
    if (form == ':' && minutes == null || form == "o'clock" && minutes != null || form == null && !asked) return null;
    // "15 : 30" is not how a time is written, and "at 15 30" is two numbers.
    if (form == ':' && _gap.hasMatch(match[0]!.substring(match[0]!.indexOf(digits)))) return null;
    final said = form != null && form.length > 1; // "heures", "o'clock"
    return _Clock(
      (hour * 60 + minute + more) % 1440,
      asked: said || asked && form != 'h' && !(form == ':' && digits.startsWith('0')),
      doubt: form == null
          ? _Doubt.count
          : !asked && (form.startsWith('heure') || form == 'h' && hour >= 1 && hour < 5)
          ? _Doubt.length
          : null,
    );
  });

  /// "in 2 hours": a date and a time at once.
  _Match? _instantAt(int at, Language spoken) => _read(at, spoken == Language.en ? _elapsedEn : _elapsedFr, (match) {
    final words = match.namedGroup('words'), more = match.namedGroup('more'), unit = match.namedGroup('unit') ?? '';
    final int minutes;
    if (words != null) {
      minutes = switch (words) {
        _ when words.contains('and a half') || words.endsWith('demie') => 90,
        _ when words.contains('half') || words.contains('demi') => 30,
        _ when words.startsWith('trois') => 45,
        _ when words.contains('quart') => 15,
        _ => 60,
      };
    } else {
      // "in 30m" is a time; "in 30 m" may be a distance.
      if (unit == 'm' && match[0]!.contains(RegExp(r'\d\s+m')) ||
          more != null && (unit != 'h' || int.parse(more) > 59)) {
        return null;
      }
      minutes = int.parse(match.namedGroup('count')!) * (unit.startsWith('h') ? 60 : 1) + int.parse(more ?? '0');
    }
    final instant = now.add(Duration(minutes: minutes));
    final wall = toWall(instant.add(const Duration(minutes: 1) - const Duration(microseconds: 1)), zone);
    return _When(date: dateOf(wall), minute: minuteOfDay(wall));
  });

  _Match? _dateAt(int at, Language spoken, bool own) {
    final matches = [
      _read(at, spoken == Language.en ? _dayWordEn : _dayWordFr, (match) {
        final word = match[0]!;
        if (!own && word.length <= 3) return null;
        final days = switch (word) {
          'today' || 'tod' || "aujourd'hui" || 'auj' => 0,
          _ when word.contains('after') || word.startsWith('apres') => 2,
          _ => 1,
        };
        return _When(date: _plusDays(today, days), today: days == 0);
      }),
      _read(at, spoken == Language.en ? _weekdayEn : _weekdayFr, (match) => _weekdayOf(at, match, spoken, own)),
      if (spoken == Language.en) _read(at, _weekdayNextWeekEn, (match) => _weekdayOf(at, match, spoken, own)),
      _read(
        at,
        spoken == Language.en ? _weekdayNumberEn : _weekdayNumberFr,
        (match) => _numbered(at, match, spoken, own),
      ),
      _read(
        at,
        spoken == Language.en ? _nextWeekEn : _nextWeekFr,
        (_) => _When(date: _plusDays(weekOf(today, settings.weekStart), 7)),
      ),
      _read(at, spoken == Language.en ? _inDaysEn : _inDaysFr, (match) {
        final count = int.parse(match[1]!);
        final unit = match[2]!;
        if (unit.startsWith('m')) return _When(date: _plusMonths(today, count));
        return _When(date: _plusDays(today, unit.startsWith('d') || unit.startsWith('j') ? count : count * 7));
      }),
      _calendarDateAt(at, spoken, own),
      _weekdayAndDateAt(at, spoken, own),
    ];
    return _longest(matches);
  }

  _Match? _longest(List<_Match?> matches) =>
      matches.nonNulls.fold(null, (best, match) => best == null || match.end > best.end ? match : best);

  /// A date by its number: with a month, a year, or "le" before it.
  _Match? _calendarDateAt(int at, Language spoken, bool own) => _longest([
    _read(
      at,
      _numeric,
      (match) => _dated(
        match[1]!,
        int.parse(match[2]!),
        match[3],
        doubt: switch (match[0]!) {
          '1/2' || '1/3' || '2/3' || '1/4' || '3/4' => _Doubt.fraction,
          '24/7' => _Doubt.always,
          _ => null,
        },
      ),
    ),
    _read(at, _iso, (match) => _dated(match[3]!, int.parse(match[2]!), match[1])),
    for (final pattern in spoken == Language.en ? [_dayMonthEn, _monthDayEn, _monthDayYearEn] : [_dayMonthFr])
      _read(at, pattern, (match) {
        final month = match.namedGroup('month')!, day = match.namedGroup('day')!, year = match.namedGroup('year');
        if (!own && month.length <= 3 && !_wholeMonths.contains(month)) return null;
        if (!_isOrdinal(day, match.namedGroup('nth'))) return null;
        // "dec 15, 2000 steps": after a comma, a year that is over is a number of something else.
        if (pattern == _monthDayYearEn && int.parse(year!) < today.year) return null;
        return _dated(day, _monthOf(month, spoken), year);
      }),
    if (spoken == Language.fr)
      _read(at, _theDay, (match) {
        final day = int.parse(match[1]!);
        if (match[2] != null) {
          final date = DateTime.utc(today.year, today.month + 1, day);
          return date.day == day ? _When(date: date, named: true) : null;
        }
        return _dayOfMonth(day, _Doubt.count);
      }),
  ]);

  /// The next day with the number [day], today included.
  _When? _dayOfMonth(int day, _Doubt? doubt) {
    for (var month = 0; month < 12; month++) {
      final date = DateTime.utc(today.year, today.month + month, day);
      if (date.day == day && day > 0 && !date.isBefore(today)) return _When(date: date, doubt: doubt);
    }
    return null;
  }

  /// "lundi 14", "friday 11th": the next such day whose number is that one.
  _When? _numbered(int at, RegExpMatch match, Language spoken, bool own) {
    final weekday = _weekdayOf(at, match, spoken, own)?.date!.weekday;
    final number = match.namedGroup('number')!, ordinal = match.namedGroup('nth');
    if (weekday == null || !_isOrdinal(number, ordinal)) return null;
    for (var ahead = 0; ahead < 62; ahead++) {
      final date = _plusDays(today, ahead);
      if (date.day == int.parse(number) && date.weekday == weekday) {
        return _When(date: date, named: true, doubt: _Doubt.count);
      }
    }
    // "friday 9" may be nine o'clock; "vendredi 9" and "friday 9th" are a day, whose weekday is wrong.
    if (spoken == Language.en && ordinal == null) return null;
    final date = _dayOfMonth(int.parse(number), null)?.date;
    return date == null ? null : _When(date: date, named: true, weekdayDiffers: true, doubt: _Doubt.count);
  }

  /// "vendredi 15 décembre", "friday, dec 15th": one date, which counts also when it falls on another weekday.
  _Match? _weekdayAndDateAt(int at, Language spoken, bool own) {
    final day = _read(
      at,
      spoken == Language.en ? _weekdayEn : _weekdayFr,
      (match) => _weekdayOf(at, match, spoken, own),
    );
    if (day == null) return null;
    final gap = _beforeDate.matchAsPrefix(text, day.end);
    if (gap == null) return null;
    // "vendredi le 15": there "le" belongs to the date itself.
    final date = _calendarDateAt(gap.end, spoken, own) ?? _calendarDateAt(gap.start + gap[1]!.length, spoken, own);
    if (date == null) return null;
    final written = (date.value as _When).date!;
    return (
      end: date.end,
      value: _When(date: written, named: true, weekdayDiffers: written.weekday != (day.value as _When).date!.weekday),
    );
  }

  _When? _weekdayOf(int at, RegExpMatch match, Language spoken, bool own) {
    final word = match.namedGroup('day')!;
    if (word.length == 3) {
      // "Sam" is a name except as the first word, where keyboards write the capital themselves (CAP-003).
      final start = at + match[0]!.indexOf(word);
      final written = source.slice(start, start + 3);
      final first = text.substring(0, start).trim().isEmpty;
      final lower = written.substring(1) == written.substring(1).toLowerCase();
      if (!own || !lower || !first && written[0] != written[0].toLowerCase()) return null;
    }
    final names = spoken == Language.en ? _weekdaysEn : _weekdaysFr;
    final weekday = names.indexWhere((name) => name.startsWith(word)) + 1;
    if (match.groupNames.contains('next') && match.namedGroup('next') != null) {
      return _When(
        date: _plusDays(weekOf(today, settings.weekStart), 7 + (weekday - settings.weekStart) % 7),
        named: true,
      );
    }
    return _When(
      date: _plusDays(today, (weekday - today.weekday - 1) % 7 + 1),
      named: true,
      doubt: _otherWords.contains(word) ? _Doubt.word : null,
    );
  }

  /// The date of a day and a month; with no [year], the next one that is not past. Null when it does not exist.
  _When? _dated(String dayText, int month, String? year, {_Doubt? doubt}) {
    final day = int.parse(dayText);
    final first = year == null ? today.year : int.parse(year);
    for (var candidate = first; candidate <= (year == null ? first + 8 : first); candidate++) {
      final date = DateTime.utc(candidate, month, day);
      if (date.month == month && date.day == day && (year != null || !date.isBefore(today))) {
        return _When(date: date, named: true, doubt: doubt);
      }
    }
    return null;
  }
}

int _max(int a, int b) => a > b ? a : b;

/// Whether [suffix], when there is one, is how the day is said: 1st, 2nd, 3rd, 4th, 21st; in French only 1er.
bool _isOrdinal(String day, String? suffix) {
  final number = int.parse(day);
  final expected = switch (number % 10) {
    _ when number ~/ 10 == 1 => 'th',
    1 => 'st',
    2 => 'nd',
    3 => 'rd',
    _ => 'th',
  };
  return suffix == null || suffix == expected || suffix == 'er' && number == 1;
}

DateTime _plusDays(DateTime day, int count) => DateTime.utc(day.year, day.month, day.day + count);

/// The same day number [count] months later, or the last day of a shorter month.
DateTime _plusMonths(DateTime day, int count) {
  final last = DateTime.utc(day.year, day.month + count + 1, 0);
  return day.day < last.day ? DateTime.utc(last.year, last.month, day.day) : last;
}

int _monthOf(String word, Language spoken) =>
    (spoken == Language.en ? _monthsEn : _monthsFr).indexWhere((names) => names.contains(word)) + 1;

// Every pattern below reads folded text: lower case, no accents.
const _weekdaysEn = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
const _weekdaysFr = ['lundi', 'mardi', 'mercredi', 'jeudi', 'vendredi', 'samedi', 'dimanche'];
const _monthsEn = [
  ['january', 'jan'], ['february', 'feb'], ['march', 'mar'], ['april', 'apr'], ['may'], ['june', 'jun'], //
  ['july', 'jul'],
  ['august', 'aug'],
  ['september', 'sept', 'sep'],
  ['october', 'oct'],
  ['november', 'nov'],
  ['december', 'dec'],
];
const _monthsFr = [
  ['janvier', 'janv'],
  ['fevrier', 'fevr', 'fev'],
  ['mars'],
  ['avril', 'avr'],
  ['mai'],
  ['juin'],
  ['juillet', 'juil'], //
  ['aout'], ['septembre', 'sept'], ['octobre', 'oct'], ['novembre', 'nov'], ['decembre', 'dec'],
];
const _wholeMonths = {'may', 'mai'};

/// Short weekdays that are also words: a game, the sea, to marry.
const _otherWords = {'jeu', 'mer', 'sun', 'sat', 'wed'};

String _month(List<List<String>> names) =>
    '(?<month>${(names.expand((all) => all).toList()..sort((a, b) => b.length - a.length)).join('|')})\\.?';
const _dayEn = r'(?<day>\d{1,2})(?<nth>st|nd|rd|th)?';
String _days(List<String> names) => '(?<day>${[...names, for (final name in names) name.substring(0, 3)].join('|')})';

final _space = RegExp(r'\s');
final _gap = RegExp(r'\s+');

/// A pattern that must be followed by a space, the end, or punctuation before one of them (CAP-003).
RegExp _token(String body) => RegExp('(?:$body)(?=[.,;:!?]*(?:\\s|\$))', unicode: true);

final _punctuation = RegExp(r'[.,;:!?]*');
final _link = RegExp(r"(^|\s)(at|a|on|le|this|ce|by|before|pour|avant|d'ici)\s+$");
final _linkWord = RegExp(r"(?:on|le|this|ce|by|before|pour|avant|d'ici)\s+");

/// Words that go on after a time or a day, as in "at 3 with Bob".
final _settling = RegExp(
  r'(?:with|for|in|on|at|by|and|or|to|then|before|after|near|if|from|until|avec|pour|chez|en|dans|sur|et|ou|puis|avant|apres|sauf|si|au|aux)(?!\S)',
);

/// An article or the like at the end: the word after it is a noun.
final _article = RegExp(
  r"(?:^|\s)(?:un|une|le|la|les|des|du|de|au|aux|ce|cet|mon|ma|mes|son|sa|ses|notre|votre|leur|en|the|a|an|my|your|his|her|our|their|some|of|in)\s+$",
);

final _name = _token(r'([#@])(?:("[^"]+")|[\p{L}\p{N}_-]+)');
final _priority = _token(r'!([123])');
final _level = _token(r'!(whisper|nudge|nag|alarm)');
final _marks = RegExp(r'!{2,3}(?=\s|$)');
final _estimate = _token(r'~(?:(\d{1,4})m(?:in)?|(\d{1,2})h(\d{2})?)');
final _reminderEn = _token(r'\^(\d{1,5})([mhd])');
final _reminderFr = _token(r'\^(\d{1,5})([mhj])');

final _partEn = _token(r'(this\s+|in\s+the\s+)?(morning|afternoon|evening|tonight|night)');
final _partFr = _token(r"(cet?\s+|du\s+|au\s+|de\s+l')?(matin|apres[- ]midi|aprem|soir)");
final _thisNoon = _token(r'ce\s+midi');
final _halfClock = _token(r'(?:(at|a|vers)\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm|a\.m\.?|p\.m\.?)');
final _clock = _token(
  r"(?:(?<link>at|a|vers)\s+)?"
  r"(?:(?<word>noon|midi|midnight|minuit)|(?<hour>\d{1,2})(?:\s*(?<form>:|heures?|h|o'clock)(?:\s*(?<minute>\d{2}))?)?)"
  r'(?:\s+(?<more>et\s+demie?|et\s+quart|moins\s+le\s+quart))?',
);
final _elapsedEn = _token(
  r'in\s+(?:(?<words>half an hour|an hour and a half|an hour|a quarter of an hour)'
  r'|(?<count>\d{1,4})\s*(?<unit>mins?|minutes?|m|hours?|hrs?|h)(?:\s*(?<more>\d{2}))?)',
);
final _elapsedFr = _token(
  r"dans\s+(?:(?<words>une heure et demie|une heure|une demie?[- ]heure|un quart d'heure|trois quarts d'heure)"
  r'|(?<count>\d{1,4})\s*(?<unit>mins?|minutes?|m|heures?|h)(?:\s*(?<more>\d{2}))?)',
);

const _edgeText =
    r'(?:(?<word>noon|midi|midnight|minuit)|(?<hour>\d{1,2})(?:\s*(?<form>:|h)(?:eures?)?(?:\s*(?<minute>\d{2}))?)?'
    r'(?:\s*(?<half>am|pm|a\.m\.?|p\.m\.?))?)';
final _edge = RegExp(_edgeText);
final _lastEdge = _token(_edgeText);
final _rangeOpens = RegExp(r'(?:de|du|from|entre|between)\s+');
final _rangeTo = RegExp(r'\s+(?:a|au|et|to|and|until|till)\s+');
final _dash = RegExp(r'\s*[-–]\s*');
final _dayNumber = RegExp(r'(\d{1,2})(?:er)?(?=\s)');
final _lastDayNumber = _token(r'\d{1,2}');

final _dayWordEn = _token(r'today|tod|(?:the\s+)?day\s+after\s+tomorrow|tomorrow|tmr');
final _dayWordFr = _token("aujourd'hui|auj|apres[- ]demain|demain|dem");
final _weekdayEn = _token('(?<next>next\\s+)?${_days(_weekdaysEn)}');
final _weekdayNextWeekEn = _token('${_days(_weekdaysEn)}(?<next>\\s+next\\s+week)');
final _weekdayFr = _token('${_days(_weekdaysFr)}(?<next>\\s+prochain|\\s+(?:de\\s+)?(?:la\\s+)?semaine\\s+prochaine)?');
final _weekdayNumberEn = _token('${_days(_weekdaysEn)}\\s+(?:the\\s+)?(?<number>\\d{1,2})(?<nth>st|nd|rd|th)?');
final _weekdayNumberFr = _token('${_days(_weekdaysFr)}\\s+(?<number>\\d{1,2})(?<nth>er)?');
final _nextWeekEn = _token(r'next\s+week');
final _nextWeekFr = _token(r'(?:la\s+)?semaine\s+prochaine');
final _inDaysEn = _token(r'in\s+(\d{1,4})\s+(days?|weeks?|months?)');
final _inDaysFr = _token(r'dans\s+(\d{1,4})\s+(jours?|semaines?|mois)');
final _numeric = _token(r'(\d{1,2})/(\d{1,2})(?:/(\d{4}))?');
final _iso = _token(r'(\d{4})-(\d{2})-(\d{2})');
final _dayMonthEn = _token('$_dayEn\\s+${_month(_monthsEn)}(?:\\s+(?<year>\\d{4}))?');
final _dayMonthFr = _token('(?<day>\\d{1,2})(?<nth>er)?\\s+${_month(_monthsFr)}(?:\\s+(?<year>\\d{4}))?');
final _monthDayEn = _token('${_month(_monthsEn)}\\s+$_dayEn(?:\\s+(?<year>\\d{4}))?');
final _monthDayYearEn = _token('${_month(_monthsEn)}\\s+$_dayEn,\\s*(?<year>\\d{4})');
final _theDay = _token(r'le\s+(\d{1,2})(\s+du\s+mois\s+prochain)?');

/// Between a weekday and its date.
final _beforeDate = RegExp(r'([.,]?\s+)(?:le\s+)?');
