// Prints the verdicts of a lab report: dart run tool/read_report.dart report.json [name...]
// With names, exits 1 unless each of them passes or, for a test that only records, was recorded. Used by CI and to read the report that comes back from the phone.
import 'dart:convert';
import 'dart:io';

import 'package:nagdone_lab/verdicts.dart';

void main(List<String> args) {
  final report = jsonDecode(File(args.first).readAsStringSync()) as Json;
  final verdicts = allVerdicts(report);
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(report['condition']));
  verdicts.forEach((name, v) => stdout.writeln('${name.padRight(24)} $v'));

  bool answered(Verdict? v) => v != null && (v.ok ?? v.text.startsWith('recorded'));
  final wanted = args.skip(1).where((n) => !answered(verdicts[n])).toList();
  if (wanted.isNotEmpty) {
    stdout.writeln('NOT PASSED: ${wanted.join(', ')}');
    exitCode = 1;
  }
}
