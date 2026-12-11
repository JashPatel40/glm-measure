// Runs every repository validator.
//
//   dart run tool/validate_all.dart              all tracked files
//   dart run tool/validate_all.dart --staged     only files staged for commit
//   dart run tool/validate_all.dart --self-test  check the validators themselves
//   dart run tool/validate_all.dart --root <dir> inspect another checkout
//
// Exit code 0 = no critical findings, 1 = at least one critical finding.
// Advisory validators report findings but never fail the run.
import 'dart:io';

import 'validators/common.dart';
import 'validators/layer_boundaries.dart' as layers;
import 'validators/repo_health.dart' as health;
import 'validators/secrets_and_identifiers.dart' as secrets;
import 'validators/tracked_files_policy.dart' as tracked;

final _validators = <Validator>[
  secrets.validator,
  tracked.validator,
  layers.validator,
  health.validator,
];

// `main` cannot return an exit code in Dart, so exit explicitly.
void main(List<String> args) => exit(_run(args));

int _run(List<String> args) {
  if (args.contains('--self-test')) return _selfTest();
  final rootIndex = args.indexOf('--root');
  final root = Directory(
    rootIndex >= 0 && rootIndex + 1 < args.length
        ? args[rootIndex + 1]
        : Directory.current.path,
  );
  final ctx = Context(root, staged: args.contains('--staged'));

  var failed = 0, warned = 0;
  for (final v in _validators) {
    final findings = v.run(ctx);
    final label = findings.isEmpty
        ? 'PASS'
        : v.critical
        ? 'FAIL'
        : 'WARN';
    stdout.writeln('[$label] ${v.name}${v.critical ? '' : ' [advisory]'}');
    for (final f in findings.take(20)) {
      stdout.writeln('       $f');
    }
    if (findings.length > 20) {
      stdout.writeln('       ... and ${findings.length - 20} more');
    }
    if (findings.isNotEmpty) v.critical ? failed++ : warned++;
  }
  stdout.writeln(
    '\n${failed == 0 ? 'OK' : 'BLOCKED'}: $failed critical, $warned advisory',
  );
  if (failed > 0) {
    stdout.writeln(
      'Move secrets and identifiers out of git (and rotate any real secret: it '
      'stays in history). Keep captures, builds and keys local.',
    );
  }
  return failed == 0 ? 0 : 1;
}

int _selfTest() {
  var problems = 0;
  for (final v in _validators) {
    final broken = v.selfTest();
    stdout.writeln(
      '[${broken.isEmpty ? 'PASS' : 'FAIL'}] self-test: ${v.name}',
    );
    for (final b in broken) {
      stdout.writeln('       $b');
    }
    problems += broken.length;
  }
  return problems == 0 ? 0 : 1;
}
