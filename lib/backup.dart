import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'measurement_history.dart';
import 'inspection_setup.dart';
import 'inspection_report.dart';
import 'inspection_units.dart';

const _channel = MethodChannel('glm_measure/backup');

List<Map<String, dynamic>> mergeRows(
  List<Map<String, dynamic>> existing,
  List<Map<String, dynamic>> incoming, {
  String Function(Map<String, dynamic>)? key,
}) {
  String identity(Map<String, dynamic> row) =>
      key?.call(row) ?? row['id']?.toString() ?? jsonEncode(row);
  final ids = existing.map(identity).toSet();
  return [...existing, ...incoming.where((r) => ids.add(identity(r)))];
}

class BackupData {
  BackupData(this.history, this.inspections, this.templates);
  final List<Map<String, dynamic>> history, inspections, templates;
  Map<String, dynamic> toJson() => {
    'version': 1,
    'history': history,
    'inspections': inspections,
    'templates': templates,
  };
  factory BackupData.fromJson(Map<String, dynamic> json) {
    if (json['version'] != 1) throw const FormatException('Unsupported backup');
    List<Map<String, dynamic>> rows(String key) =>
        (json[key] as List).cast<Map<String, dynamic>>();
    final data = BackupData(
      rows('history'),
      rows('inspections'),
      rows('templates'),
    );
    for (final row in data.history) {
      validateReading(row);
    }
    for (final row in [...data.inspections, ...data.templates]) {
      if (row['name'] is! String ||
          row['blades'] is! int ||
          row['positions'] is! int ||
          row['blades'] < 1 ||
          row['positions'] < 1 ||
          row['blades'] > 64 ||
          row['positions'] > 64)
        throw const FormatException('Invalid setup');
    }
    for (final row in data.inspections) {
      DateTime.parse(row['created']);
      InspectionSummary(row);
      for (final attempt in (row['attempts'] as List).cast<Setup>()) {
        DateTime.parse(attempt['at']);
        if (attempt['blade'] is! int ||
            attempt['position'] is! int ||
            attempt['blade'] < 1 ||
            attempt['blade'] > row['blades'] ||
            attempt['position'] < 1 ||
            attempt['position'] > row['positions'])
          throw const FormatException('Invalid inspection position');
        if (attempt['laser'] != null) {
          validateReading(attempt['laser']);
          if (attempt['negativeVerifiedAt'] != null &&
              !_validVerificationTimestamp(attempt['negativeVerifiedAt'])) {
            throw const FormatException('Invalid verification timestamp');
          }
        } else if (attempt['manualMm'] is! num ||
            !attempt['manualMm'].isFinite ||
            attempt['manualMm'] < 0) {
          throw const FormatException('Invalid manual reading');
        }
      }
    }
    return data;
  }
  static bool _validVerificationTimestamp(Object? value) {
    if (value is! String || value.isEmpty) return false;
    try {
      DateTime.parse(value);
      return true;
    } on FormatException {
      return false;
    }
  }
  static void validateReading(Map<String, dynamic> row) {
    final reading = SavedMeasurement.fromJson(row);
    if (!inspectionUnits.containsKey(reading.unit) ||
        !reading.rawMeters.isFinite ||
        reading.rawMeters < 0 ||
        !(reading.offsetMillimeters?.isFinite ?? true) ||
        !(reading.correctedMm?.isFinite ?? true))
      throw const FormatException('Invalid history reading');
  }

  Future<bool> export() async {
    final file = File(
      '${(await getTemporaryDirectory()).path}/sendme-backup.json',
    );
    final rows = toJson();
    await Isolate.run(
      () => file.writeAsStringSync(jsonEncode(rows), flush: true),
    );
    return await _channel.invokeMethod<bool>('export', file.path) ?? false;
  }

  static Future<BackupData?> importBackup() async {
    final file = File(
      '${(await getTemporaryDirectory()).path}/sendme-import.json',
    );
    if (await _channel.invokeMethod<bool>('import', file.path) != true)
      return null;
    return Isolate.run(
      () => BackupData.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      ),
    );
  }
}

List<Setup> mergeInspections(List<Setup> existing, List<Setup> incoming) {
  final rows = [...existing];
  for (final item in incoming) {
    final index = rows.indexWhere((s) => inspectionId(s) == inspectionId(item));
    if (index < 0) {
      rows.add(item);
    } else {
      final local = rows[index];
      if (local['blades'] != item['blades'] ||
          local['positions'] != item['positions']) {
        throw const FormatException('Conflicting inspection dimensions');
      }
      rows[index] = {
        ...local,
        'attempts':
            mergeRows(
              (local['attempts'] as List).cast<Setup>(),
              (item['attempts'] as List).cast<Setup>(),
            )..sort(
              (a, b) =>
                  DateTime.parse(a['at']).compareTo(DateTime.parse(b['at'])),
            ),
      };
    }
  }
  return rows;
}
