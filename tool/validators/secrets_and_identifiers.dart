import 'common.dart';

// High-confidence patterns only, so placeholders in documentation stay allowed.
final _secretPatterns = <String, RegExp>{
  'AWS access key': RegExp(r'AKIA[0-9A-Z]{16}'),
  'private key block': RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----'),
  'GitHub token': RegExp(
    r'gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,}',
  ),
  'Google API key': RegExp(r'AIza[0-9A-Za-z_\-]{35}'),
  'Slack token': RegExp(r'xox[baprs]-[0-9A-Za-z\-]{10,}'),
  'literal signing password': RegExp(
    r'''(storePassword|keyPassword)\s*[=:]\s*["'][^"'$]{4,}["']''',
  ),
};

// Bluetooth device addresses identify a physical instrument and stay local.
// Exactly six pairs. A longer run of pairs (for example a 32-pair SHA-256
// certificate fingerprint, which is public) is not a device address, so a
// match may not touch further hex pairs on either side.
final _bluetoothAddress = RegExp(
  r'(?<![0-9A-Fa-f])(?<![0-9A-Fa-f]{2}:)'
  r'(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}'
  r'(?![0-9A-Fa-f]|:[0-9A-Fa-f]{2})',
);

bool _isPlaceholderAddress(String address) {
  final hex = address.replaceAll(':', '').toLowerCase();
  return RegExp(r'^(.)\1+$').hasMatch(hex) ||
      hex == 'aabbccddeeff' ||
      hex == '112233445566';
}

List<Finding> checkText(String path, String text) {
  final findings = <Finding>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    for (final entry in _secretPatterns.entries) {
      if (entry.value.hasMatch(line)) {
        findings.add(Finding('$path:${i + 1}', 'looks like a ${entry.key}'));
      }
    }
    for (final m in _bluetoothAddress.allMatches(line)) {
      if (!_isPlaceholderAddress(m.group(0)!)) {
        findings.add(
          Finding('$path:${i + 1}', 'contains a Bluetooth device address'),
        );
      }
    }
  }
  return findings;
}

List<Finding> run(Context ctx) {
  final findings = <Finding>[];
  for (final path in ctx.files) {
    if (path.endsWith('.lock')) continue;
    final text = ctx.read(path);
    if (text != null) findings.addAll(checkText(path, text));
  }
  return findings;
}

List<String> selfTest() {
  // Fixtures are assembled at run time so this file never matches itself.
  final problems = <String>[];
  final cases = <String, bool>{
    'k = ${'AK'}${'IA'}ABCDEFGHIJKLMNOP': true,
    '-----${'BEGIN'} RSA ${'PRIVATE'} KEY-----': true,
    'id de:ad:be:ef:${'12'}:34': true,
    'id aa:aa:aa:aa:aa:aa': false,
    'id ${'AA:BB:CC:DD'}:EE:FF': false,
    "storePassword = '${'hunter'}22'": true,
    'storePassword = System.getenv("X")': false,
    'plain text 12:30:45 time': false,
    // A certificate fingerprint is 32 pairs and public: never an address.
    'fp ${List.generate(32, (i) => (i * 7 + 3).toRadixString(16).padLeft(2, '0')).join(':')}':
        false,
    // Seven pairs is not an address either.
    'seven de:ad:be:ef:${'12'}:34:56': false,
    // An address followed by punctuation still counts.
    'addr de:ad:be:ef:${'12'}:34: noted': true,
  };
  cases.forEach((text, expected) {
    final hit = checkText('fixture', text).isNotEmpty;
    if (hit != expected) problems.add('"$text" expected flagged=$expected');
  });
  return problems;
}

const validator = Validator(
  'Secrets and device identifiers',
  true,
  run,
  selfTest,
);
