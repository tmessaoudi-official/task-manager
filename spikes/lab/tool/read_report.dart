// Prints the verdicts of a lab report: dart run tool/read_report.dart report.json [name...]
// With names, exits 1 unless each of them passes. Used by CI and to read the report that comes back from the phone.
import 'dart:convert';
import 'dart:io';

import 'package:nagdone_lab/verdicts.dart';

void main(List<String> args) {
  final report = jsonDecode(File(args.first).readAsStringSync()) as Json;
  final verdicts = allVerdicts(report);
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(report['condition']));
  verdicts.forEach((name, v) => stdout.writeln('${name.padRight(24)} $v'));

  final wanted = args.skip(1).where((n) => verdicts[n]?.ok != true).toList();
  if (wanted.isNotEmpty) {
    stdout.writeln('NOT PASSED: ${wanted.join(', ')}');
    exitCode = 1;
  }
}
