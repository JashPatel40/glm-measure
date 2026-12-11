import 'dart:io';

import 'common.dart';

/// Files a contributor-ready repository should have, with the reason.
const _required = <String, String>{
  'README.md': 'project overview and setup',
  'CHANGELOG.md': 'release history',
  'CONTRIBUTING.md': 'how to contribute',
  'SECURITY.md': 'how to report a vulnerability',
  '.github/PULL_REQUEST_TEMPLATE.md': 'evidence required on every pull request',
  'docs/ARCHITECTURE.md': 'structure and data flow',
  'docs/HARDWARE_TESTING.md': 'physical validation procedure',
};

final _markdownLink = RegExp(r'\]\(([^)\s#]+)(?:#[^)]*)?\)');
final _backtickPath = RegExp(
  r'`((?:lib|test|tool|docs|android|\.github)/[A-Za-z0-9_./\-]+\.[a-z]+)`',
);

bool _external(String target) =>
    target.startsWith('http') ||
    target.startsWith('mailto:') ||
    target.startsWith('kiro-artifact:');

/// Links and `path/in/backticks` in a Markdown file that point nowhere.
List<Finding> brokenReferences(
  String path,
  String text,
  bool Function(String) exists,
) {
  final findings = <Finding>[];
  final dir = path.contains('/')
      ? path.substring(0, path.lastIndexOf('/'))
      : '';
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    for (final m in _markdownLink.allMatches(lines[i])) {
      final target = m.group(1)!;
      if (_external(target)) continue;
      final resolved = target.startsWith('/')
          ? target.substring(1)
          : (dir.isEmpty ? target : '$dir/$target');
      if (!exists(_normalize(resolved))) {
        findings.add(
          Finding('$path:${i + 1}', 'link target "$target" not found'),
        );
      }
    }
    for (final m in _backtickPath.allMatches(lines[i])) {
      if (!exists(m.group(1)!)) {
        findings.add(
          Finding(
            '$path:${i + 1}',
            'referenced file "${m.group(1)}" not found',
          ),
        );
      }
    }
  }
  return findings;
}

String _normalize(String path) {
  final out = <String>[];
  for (final part in path.split('/')) {
    if (part == '..') {
      if (out.isNotEmpty) out.removeLast();
    } else if (part != '.' && part.isNotEmpty) {
      out.add(part);
    }
  }
  return out.join('/');
}

List<Finding> run(Context ctx) {
  final tracked = ctx.files.toSet();
  bool exists(String p) =>
      tracked.contains(p) ||
      Directory('${ctx.root.path}/$p').existsSync() ||
      File('${ctx.root.path}/$p').existsSync();
  final findings = <Finding>[];
  if (!ctx.staged) {
    _required.forEach((file, why) {
      if (!tracked.contains(file)) findings.add(Finding(file, 'missing: $why'));
    });
  }
  for (final path in ctx.files.where((p) => p.endsWith('.md'))) {
    final text = ctx.read(path);
    if (text != null) findings.addAll(brokenReferences(path, text, exists));
  }
  return findings;
}

List<String> selfTest() {
  final problems = <String>[];
  const known = {'docs/ARCHITECTURE.md', 'lib/main.dart'};
  bool exists(String p) => known.contains(p);
  void expectCount(String text, int count) {
    final got = brokenReferences('docs/x.md', text, exists).length;
    if (got != count) {
      problems.add('"$text" expected $count findings, got $got');
    }
  }

  expectCount('See [arch](ARCHITECTURE.md) and `lib/main.dart`.', 0);
  expectCount('See [gone](MISSING.md).', 1);
  expectCount('Uses `lib/missing.dart` here.', 1);
  expectCount(
    '[web](https://example.com) and [top](../docs/ARCHITECTURE.md)',
    0,
  );
  return problems;
}

const validator = Validator(
  'Repository health (advisory)',
  false,
  run,
  selfTest,
);
