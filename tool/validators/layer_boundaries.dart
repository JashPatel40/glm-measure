import 'common.dart';

/// Pure-logic files may import only what is listed here. Everything else is a
/// violation. Entries match the full import or a relative file name.
const _pure = <String, Set<String>>{
  'lib/bosch_protocol.dart': {'dart:typed_data'},
  'lib/inspection_units.dart': <String>{},
  'lib/json_storage.dart': {
    'dart:convert',
    'dart:io',
    'dart:isolate',
    'dart:math',
  },
  'lib/measurement_history.dart': {
    'dart:io',
    'package:path_provider/path_provider.dart',
    'json_storage.dart',
  },
};

/// Only these files may talk to the Bluetooth plugin. `main.dart` is allowed
/// today because it still imports two types; shrink this list over time.
const _bluetoothPluginUsers = {'lib/diagnostics.dart', 'lib/main.dart'};

final _import = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''');
final _literalWrite = RegExp(r'\.write\(\s*\[');

bool _allowed(String import, Set<String> allowed) =>
    allowed.contains(import) ||
    allowed.any((a) => !a.contains(':') && import.endsWith('/$a'));

List<Finding> checkSource(String path, String text) {
  final findings = <Finding>[];
  final lines = text.split('\n');
  final allowed = _pure[path];
  for (var i = 0; i < lines.length; i++) {
    final where = '$path:${i + 1}';
    final import = _import.firstMatch(lines[i])?.group(1);
    if (import != null) {
      if (allowed != null && !_allowed(import, allowed)) {
        findings.add(
          Finding(where, 'pure logic file must not import "$import"'),
        );
      }
      if (import.startsWith('package:universal_ble/') &&
          !_bluetoothPluginUsers.contains(path)) {
        findings.add(
          Finding(where, 'only diagnostics.dart may use the Bluetooth plugin'),
        );
      }
    }
    // Protocol bytes come from bosch_protocol.dart, never from inline lists.
    if (_literalWrite.hasMatch(lines[i])) {
      findings.add(
        Finding(where, 'write a named command from bosch_protocol.dart'),
      );
    }
  }
  return findings;
}

List<Finding> run(Context ctx) {
  final findings = <Finding>[];
  for (final path in ctx.files) {
    if (!path.startsWith('lib/') || !path.endsWith('.dart')) continue;
    final text = ctx.read(path);
    if (text != null) findings.addAll(checkSource(path, text));
  }
  return findings;
}

List<String> selfTest() {
  final problems = <String>[];
  void expectHit(String path, String code, bool expected) {
    final hit = checkSource(path, code).isNotEmpty;
    if (hit != expected) {
      problems.add('$path "$code" expected flagged=$expected');
    }
  }

  expectHit('lib/bosch_protocol.dart', "import 'dart:typed_data';", false);
  expectHit(
    'lib/bosch_protocol.dart',
    "import 'package:flutter/material.dart';",
    true,
  );
  expectHit('lib/inspection_units.dart', "import 'dart:io';", true);
  expectHit(
    'lib/measurement_history.dart',
    "import 'json_storage.dart';",
    false,
  );
  expectHit(
    'lib/history_view.dart',
    "import 'package:universal_ble/universal_ble.dart';",
    true,
  );
  expectHit(
    'lib/diagnostics.dart',
    "import 'package:universal_ble/universal_ble.dart';",
    false,
  );
  expectHit(
    'lib/diagnostics.dart',
    'await c.write([0xc0, 0x56], withResponse: true);',
    true,
  );
  expectHit(
    'lib/diagnostics.dart',
    'await c.write(measureKey, withResponse: true);',
    false,
  );
  return problems;
}

const validator = Validator(
  'Layer boundaries (protocol, storage, Bluetooth)',
  true,
  run,
  selfTest,
);
