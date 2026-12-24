import 'dart:io';

/// The data rows of `docs/spec/corpus/<name>.tsv`, by column name. Expected values live there and nowhere else (QLT-003).
List<Map<String, String>> readCorpus(String name) {
  final lines = File('../docs/spec/corpus/$name.tsv')
      .readAsLinesSync()
      .where((line) => line.isNotEmpty && !line.startsWith('#'));
  final header = lines.first.split('\t');
  return [for (final line in lines.skip(1)) Map.fromIterables(header, line.split('\t'))];
}

/// `09:30` as minutes after midnight.
int minuteOf(String clock) {
  final [hour, minute] = clock.split(':');
  return int.parse(hour) * 60 + int.parse(minute);
}
