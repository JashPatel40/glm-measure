import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'json_storage.dart';

class SavedMeasurement {
  const SavedMeasurement({
    required this.savedAt,
    required this.rawMeters,
    required this.offsetMillimeters,
    required this.unit,
    this.correctedMm,
    this.deviceId,
    this.deviceName,
    this.driver,
    this.source,
    this.id,
    this.inspectionId,
  });

  final DateTime savedAt;
  final double rawMeters;
  final double? offsetMillimeters;
  final String unit;

  final double? correctedMm;
  final String? deviceId, deviceName;

  /// Id of the device driver that took the reading. Null on older readings.
  final String? driver;
  final String? source;
  final String? id, inspectionId;
  String get sourceLabel => source ?? 'Source not recorded (older reading)';
  double get distanceMm => correctedMm ?? rawMeters * 1000;
  double get resultMm => distanceMm - (offsetMillimeters ?? 0);
  double get resultMeters => resultMm / 1000;

  factory SavedMeasurement.fromJson(Map<String, dynamic> json) =>
      SavedMeasurement(
        savedAt: DateTime.parse(json['savedAt'] as String),
        rawMeters: (json['rawMeters'] as num).toDouble(),
        offsetMillimeters: (json['offsetMillimeters'] as num?)?.toDouble(),
        unit: json['unit'] as String,
        correctedMm: (json['correctedMm'] as num?)?.toDouble(),
        deviceId: json['deviceId'] as String?,
        deviceName: json['deviceName'] as String?,
        driver: json['driver'] as String?,
        source: json['source'] as String?,
        id: json['id'] as String?,
        inspectionId: json['inspectionId'] as String?,
      );

  Map<String, Object?> toJson() => {
    'savedAt': savedAt.toIso8601String(),
    'rawMeters': rawMeters,
    'offsetMillimeters': offsetMillimeters,
    'unit': unit,
    if (correctedMm != null) 'correctedMm': correctedMm,
    if (deviceId != null) 'deviceId': deviceId,
    if (deviceName != null) 'deviceName': deviceName,
    if (driver != null) 'driver': driver,
    if (source != null) 'source': source,
    if (id != null) 'id': id,
    if (inspectionId != null) 'inspectionId': inspectionId,
  };
}

Map<DateTime, List<SavedMeasurement>> historyByDate(
  List<SavedMeasurement> readings,
) {
  final sorted = [...readings]..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  final groups = <DateTime, List<SavedMeasurement>>{};
  for (final reading in sorted) {
    final date = reading.savedAt.toLocal();
    groups
        .putIfAbsent(DateTime(date.year, date.month, date.day), () => [])
        .add(reading);
  }
  return groups;
}

class MeasurementHistory {
  MeasurementHistory({this.storageFile});
  final File? storageFile;
  Future<File> _file() async {
    if (storageFile != null) return storageFile!;
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/measurement-history.json');
  }

  Future<List<SavedMeasurement>> load() async {
    final file = await _file();
    final rows = await readJsonRows(file);
    final pending = pendingRecords(file);
    final ids = rows.map((r) => r['id']).toSet();
    final recovered = pending.where((r) => ids.add(r['id'])).toList().reversed;
    final all = [...recovered, ...rows].map(SavedMeasurement.fromJson).toList();
    if (pending.isNotEmpty) await save(all);
    return all;
  }

  Future<void> stage(SavedMeasurement entry) async =>
      stageRecord(await _file(), entry.toJson());

  Future<List<SavedMeasurement>> saveBatch(
    List<SavedMeasurement> current,
    List<SavedMeasurement> batch,
  ) async {
    final existing = current.map((r) => r.id).nonNulls.toSet();
    final updated = [
      ...batch.reversed.where((r) => r.id == null || existing.add(r.id!)),
      ...current,
    ];
    await save(updated);
    return updated;
  }

  Future<void> save(List<SavedMeasurement> entries) async {
    final file = await _file();
    await writeJsonRows(file, entries.map((entry) => entry.toJson()).toList());
    clearPending(file, entries.map((r) => r.id).nonNulls.toSet());
  }
}
