import 'dart:convert';
import 'dart:io';

/// One rule violation.
///
/// Messages carry file names, line numbers and rule labels only. They never
/// include the matched secret, address or capture content.
class Finding {
  const Finding(this.file, this.message);
  final String file, message;
  @override
  String toString() => '$file: $message';
}

/// The files a validator inspects: all tracked files, or only the staged ones.
class Context {
  Context(this.root, {this.staged = false});
  final Directory root;
  final bool staged;

  late final List<String> files = _listFiles();

  List<String> _listFiles() {
    final args = staged
        ? ['diff', '--cached', '--name-only', '--diff-filter=ACM', '-z']
        : ['ls-files', '-z'];
    final result = Process.runSync(
      'git',
      args,
      workingDirectory: root.path,
      stdoutEncoding: utf8,
    );
    if (result.exitCode != 0) {
      throw StateError('git ${args.first} failed: ${result.stderr}');
    }
    return (result.stdout as String)
        .split('\u0000')
        .where((p) => p.isNotEmpty)
        .toList();
  }

  /// Text of a file (the staged copy when [staged]); null when missing or binary.
  String? read(String path) {
    List<int> bytes;
    if (staged) {
      final r = Process.runSync(
        'git',
        ['show', ':$path'],
        workingDirectory: root.path,
        stdoutEncoding: null,
      );
      if (r.exitCode != 0) return null;
      bytes = r.stdout as List<int>;
    } else {
      final file = File('${root.path}/$path');
      if (!file.existsSync()) return null;
      bytes = file.readAsBytesSync();
    }
    if (bytes.contains(0)) return null;
    return utf8.decode(bytes, allowMalformed: true);
  }
}

/// A named check. [critical] failures block a commit, push or merge;
/// advisory failures are reported but do not fail the run.
class Validator {
  const Validator(this.name, this.critical, this.run, this.selfTest);
  final String name;
  final bool critical;
  final List<Finding> Function(Context) run;

  /// Returns a description of each broken expectation; empty means healthy.
  final List<String> Function() selfTest;
}
