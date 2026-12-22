import 'dart:io';

typedef Row = Map<String, String>;

/// The data rows of docs/spec/corpus/recurrence.tsv, by column name.
List<Row> readCorpus() {
  final lines = File('../../docs/spec/corpus/recurrence.tsv')
      .readAsLinesSync()
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .toList();
  final header = lines.first.split('\t');
  return [for (final line in lines.skip(1)) Map.fromIterables(header, line.split('\t'))];
}
