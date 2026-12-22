// Prints the verdicts of a lab report: dart run tool/read_report.dart report.json [name...]
// With names, exits 1 unless each of them passes. Used by CI and to read the report that comes back from the phone.
import 'dart:convert';
import 'dart:io';

import 'package:nagdone_lab/verdicts.dart';

void main(List<String> args) {
  final report = jsonDecode(File(args.first).readAsStringSync()) as Json;
  final events = (report['events']! as List).cast<Json>();
  final chains = {
    for (final e in events)
      if (e['kind'] == 'chain_started') (e['data']! as Json)['test']! as String,
  };
  final series = {for (final p in (report['presses']! as List).cast<Json>()) p['test']! as String};
  const recorded = {'restart_locked', 'restricted', 'force_stop', 'withdrawn'};

  final verdicts = <String, Verdict>{
    'packages': _packages(events),
    for (final c in chains) 'chain:$c': chain(report, c, recordOnly: recorded.contains(c)),
    for (final s in series) 'receiver:$s': receiver(report, s, _count(events, s)),
    for (final s in series.where((s) => s.startsWith('cold'))) 'cold:$s': coldDrain(report, s, _count(events, s)),
    'one_process': oneProcess(report),
    'stress': stress(report),
    'bluetooth': bluetooth(report),
    'backup': backup(report),
    'widget': widget(report),
    'native_store': Verdict(report['integrity'] == 'ok', 'integrity ${report['integrity']}'),
  };
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(report['condition']));
  verdicts.forEach((name, v) => stdout.writeln('${name.padRight(24)} $v'));

  final wanted = args.skip(1).where((n) => verdicts[n]?.ok != true).toList();
  if (wanted.isNotEmpty) {
    stdout.writeln('NOT PASSED: ${wanted.join(', ')}');
    exitCode = 1;
  }
}

int _count(List<Json> events, String test) {
  final starts = events.where((e) => e['kind'] == 'presses_started' && (e['data']! as Json)['test'] == test);
  return starts.isEmpty ? 1 : (starts.last['data']! as Json)['count']! as int;
}

Verdict _packages(List<Json> events) {
  final runs = events.where((e) => e['kind'] == 'package_checks');
  if (runs.isEmpty) return const Verdict(null, 'not run');
  final results = runs.last['data']! as Json;
  final failed = results.entries.where((e) => '${e.value}'.startsWith('FAILED')).map((e) => '${e.key} ${e.value}');
  return Verdict(failed.isEmpty, failed.isEmpty ? '${results.length} packages answer' : failed.join('; '));
}
