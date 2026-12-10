import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

String newRecordId() =>
    '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';

// Small append-only records are flushed before the full snapshot is committed.
void stageRecord(File file, Map<String, dynamic> record) {
  File('${file.path}.pending').writeAsStringSync(
    '${jsonEncode(record)}\n',
    mode: FileMode.append,
    flush: true,
  );
}

List<Map<String, dynamic>> pendingRecords(File file) {
  final journal = File('${file.path}.pending');
  if (!journal.existsSync()) return [];
  final lines = journal.readAsLinesSync();
  final rows = <Map<String, dynamic>>[];
  for (var i = 0; i < lines.length; i++) {
    try {
      rows.add(jsonDecode(lines[i]) as Map<String, dynamic>);
    } on FormatException {
      if (i != lines.length - 1) rethrow;
    }
  }
  return rows;
}

void clearPending(File file, Set<String> committed) {
  final journal = File('${file.path}.pending');
  if (!journal.existsSync()) return;
  final remaining = pendingRecords(
    file,
  ).where((r) => !committed.contains(r['id'])).toList();
  final temp = File('${journal.path}.tmp');
  temp.writeAsStringSync(
    remaining.map((r) => '${jsonEncode(r)}\n').join(),
    flush: true,
  );
  temp.renameSync(journal.path);
}

Future<List<Map<String, dynamic>>> readJsonRows(File file) async {
  final temporary = File('${file.path}.tmp');
  if (await temporary.exists()) {
    // A complete staged snapshot survives an interrupted rename.
    try {
      await Isolate.run(
        () => (jsonDecode(temporary.readAsStringSync()) as List)
            .cast<Map<String, dynamic>>()
            .toList(),
      );
      await temporary.rename(file.path);
    } on FormatException {
      // Keep the last committed snapshot when staging was interrupted.
    } on TypeError {
      // An incomplete or invalid snapshot is not a replacement.
    }
  }
  if (!await file.exists()) return [];
  return Isolate.run(
    () => (jsonDecode(file.readAsStringSync()) as List)
        .cast<Map<String, dynamic>>()
        .toList(),
  );
}

Future<void> writeJsonRows(File file, List<Map<String, dynamic>> rows) async {
  final temporary = File('${file.path}.tmp');
  await Isolate.run(
    () => temporary.writeAsStringSync(jsonEncode(rows), flush: true),
  );
  await temporary.rename(file.path);
}
