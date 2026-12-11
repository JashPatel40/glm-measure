import 'dart:io';

import 'common.dart';

/// Files that must never be tracked, with the reason shown to the contributor.
final _forbidden = <String, RegExp>{
  'build output or archive (build it in CI or locally, do not commit it)':
      RegExp(r'\.(apk|aab|ipa|exe|msi|zip|7z|tar|gz)$', caseSensitive: false),
  'Bluetooth or device capture (captures stay local)': RegExp(
    r'\.(btsnoop|btsnoop_hci|cfa|pcap|pcapng)$|(^|/)bugreport[^/]*$',
    caseSensitive: false,
  ),
  'signing key or credentials': RegExp(
    r'\.(jks|keystore|p12|pfx|pem)$|(^|/)key\.properties$|(^|/)\.env(\.(?!example$)[^/]+)?$',
    caseSensitive: false,
  ),
  'IDE or machine-specific file': RegExp(
    r'(^|/)\.idea/|\.iml$|(^|/)local\.properties$|(^|/)\.dart_tool/|(^|/)build/',
  ),
  'local-only assistant instructions, prompts or session logs': RegExp(
    r'(^|/)(AGENTS|CLAUDE)\.md$|(^|/)\.(kiro|agents|claude|codex|cursor)/|\.(prompt|transcript)$|\.session\.log$',
  ),
};

const _maxBytes = 5 * 1024 * 1024;

List<Finding> checkPath(String path) => [
  for (final entry in _forbidden.entries)
    if (entry.value.hasMatch(path)) Finding(path, 'tracked ${entry.key}'),
];

List<Finding> run(Context ctx) {
  final findings = <Finding>[];
  for (final path in ctx.files) {
    findings.addAll(checkPath(path));
    if (!ctx.staged) {
      final file = File('${ctx.root.path}/$path');
      if (file.existsSync() && file.lengthSync() > _maxBytes) {
        findings.add(Finding(path, 'larger than 5 MB; keep large files out'));
      }
    }
  }
  return findings;
}

List<String> selfTest() {
  final problems = <String>[];
  final cases = <String, bool>{
    'build/app/outputs/flutter-apk/app-debug.apk': true,
    'distribution/SendMe-Measure.apk': true,
    'capture.btsnoop': true,
    'bugreport-2026-12-08.zip': true,
    'android/key.properties': true,
    'release.jks': true,
    '.env': true,
    '.env.example': false,
    'android/local.properties': true,
    'AGENTS.md': true,
    '.kiro/steering/x.md': true,
    'lib/main.dart': false,
    'test/capture_test.dart': false,
    'docs/ARCHITECTURE.md': false,
    'tool/inspect_bosch_capture.py': false,
  };
  cases.forEach((path, expected) {
    final hit = checkPath(path).isNotEmpty;
    if (hit != expected) problems.add('$path expected flagged=$expected');
  });
  return problems;
}

const validator = Validator('Tracked files policy', true, run, selfTest);
