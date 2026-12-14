import 'package:glm_measure/diagnostics.dart';
import 'package:glm_measure/devices/bosch_glm/bosch_protocol.dart';
import 'package:glm_measure/inspection_setup.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:glm_measure/inspection_report.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glm_measure/inspection_page.dart';
import 'package:glm_measure/measurement_history.dart';
import 'package:glm_measure/json_storage.dart';
import 'package:glm_measure/backup.dart';

class TestTool extends Diagnostics {
  TestTool() {
    device = BleDevice(deviceId: 'glm', name: 'GLM 100-25 C x6170');
    connected = true;
  }
  @override
  bool get canPressMeasure => connected;
  @override
  Future<void> writeMeasureKey() async {}
  void emitDistance(double meters) {
    lastDeviceId = device!.deviceId;
    lastMeters = meters;
    readingRevision++;
    receivedAt = DateTime.now();
    update();
  }

  @override
  void dispose() {
    connected = false;
    super.dispose();
  }
}

void main() {
  test(
    '10000 records survive restart, pending recovery and date deletion',
    () async {
      final dir = await Directory.systemTemp.createTemp('glm-large-history-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/history.json');
      final history = MeasurementHistory(storageFile: file);
      final rows = List.generate(
        10000,
        (i) => SavedMeasurement(
          id: 'reading-$i',
          savedAt: DateTime(2026, 12, i < 5000 ? 8 : 9),
          rawMeters: .1,
          offsetMillimeters: 80,
          unit: 'mm',
        ),
      );
      await history.save(rows);
      final pending = SavedMeasurement(
        id: 'pending',
        savedAt: DateTime(2026, 12, 9),
        rawMeters: .2,
        offsetMillimeters: 80,
        unit: 'mm',
      );
      await history.stage(pending);
      await history.stage(pending);
      final reopened = await MeasurementHistory(storageFile: file).load();
      expect(reopened.length, 10001);
      expect(reopened.first.id, 'pending');
      await history.save(historyByDate(reopened)[DateTime(2026, 12, 8)]!);
      expect((await history.load()).length, 5000);
      expect(pendingRecords(file), isEmpty);
    },
  );
  test('negative clearance is retained but cannot complete a cell', () {
    final c = InspectionCell();
    c.add({
      'laser': SavedMeasurement(
        savedAt: DateTime(2026),
        rawMeters: .1,
        offsetMillimeters: 120,
        unit: 'mm',
      ).toJson(),
    });
    expect(c.laser!.resultMm, -20);
    expect(c.measured, isFalse);
    expect(c.clearance, isNull);
    c.add({
      ...c.attempts.last,
      'negativeVerifiedAt': DateTime.utc(2026).toIso8601String(),
    });
    expect(c.measured, isTrue);
    expect(c.clearance, -20);
    c.add({'laser': c.laser!.toJson()});
    expect(c.measured, isFalse);
  });
  test('backup merge is idempotent and retains local rows', () {
    final local = <String, dynamic>{'id': 'a', 'name': 'local'};
    final incoming = <String, dynamic>{'id': 'a', 'name': 'remote'};
    final other = <String, dynamic>{'id': 'b'};
    expect(mergeRows([local], [incoming, other, other]), [local, other]);
    expect(mergeRows([local, other], [incoming, other]), [local, other]);
  });
  test('history groups by local date newest first and preserves source', () {
    SavedMeasurement reading(int day, int hour, String? source) =>
        SavedMeasurement(
          savedAt: DateTime(2026, 12, day, hour),
          rawMeters: .125,
          offsetMillimeters: null,
          unit: 'mm',
          source: source,
        );
    final old = reading(8, 23, null),
        morning = reading(9, 8, 'Measure'),
        evening = reading(9, 18, 'Inspect · Tank A');
    final groups = historyByDate([old, morning, evening]);
    expect(groups.keys.toList(), [
      DateTime(2026, 12, 9),
      DateTime(2026, 12, 8),
    ]);
    expect(groups.values.first, [evening, morning]);
    expect(
      SavedMeasurement.fromJson(evening.toJson()).sourceLabel,
      'Inspect · Tank A',
    );
    expect(old.sourceLabel, contains('older reading'));
  });
  test('driver id round-trips and stays absent on older readings', () {
    final tagged = SavedMeasurement(
      savedAt: DateTime.utc(2026, 12, 10),
      rawMeters: .5,
      offsetMillimeters: null,
      unit: 'mm',
      driver: 'bosch-glm',
    );
    expect(SavedMeasurement.fromJson(tagged.toJson()).driver, 'bosch-glm');
    final legacy = SavedMeasurement.fromJson({
      'savedAt': '2026-01-01T00:00:00.000Z',
      'rawMeters': 0.125,
      'offsetMillimeters': null,
      'unit': 'mm',
    });
    expect(legacy.driver, isNull);
    expect(legacy.toJson().containsKey('driver'), isFalse);
  });
  test(
    'history keeps legacy readings and device metadata through saves',
    () async {
      final dir = await Directory.systemTemp.createTemp('glm-history-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/history.json');
      final history = MeasurementHistory(storageFile: file);
      final old = {
        'savedAt': '2026-01-01T00:00:00.000Z',
        'rawMeters': 0.125,
        'offsetMillimeters': 100,
        'unit': 'cm',
      };
      await file.writeAsString(jsonEncode([old]));
      final entries = await history.load();
      expect(entries.single.deviceId, isNull);
      expect(entries.single.resultMm, 25);
      final fresh = SavedMeasurement(
        savedAt: DateTime.utc(2026, 12, 9),
        rawMeters: .15,
        correctedMm: 149,
        offsetMillimeters: 100,
        unit: 'mm',
        deviceId: 'glm',
        deviceName: 'GLM 100-25 C',
      );
      await history.save([fresh, ...entries]);
      final restored = await history.load();
      expect(restored.first.toJson(), fresh.toJson());
      expect(restored.first.resultMm, 49);
      expect(restored.last.toJson(), old);
      await expectLater(
        history.save([
          SavedMeasurement(
            savedAt: DateTime.utc(2026),
            rawMeters: double.nan,
            offsetMillimeters: null,
            unit: 'mm',
          ),
        ]),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
      expect((await history.load()).length, 2);
    },
  );
  test(
    'report completion requires a clearance at every position; escapes labels for print',
    () {
      final raw = SavedMeasurement(
        savedAt: DateTime.utc(2026),
        rawMeters: .08,
        offsetMillimeters: null,
        unit: 'mm',
      );
      final s = <String, dynamic>{
        'name': 'QC <1>',
        'machine': 'M',
        'project': 'P',
        'created': '2026-01-01',
        'positions': 1,
        'blades': 1,
        'attempts': [
          {
            'blade': 1,
            'position': 1,
            'at': '2026-01-01',
            'laser': raw.toJson(),
          },
        ],
      };
      expect(InspectionSummary(s).complete, isFalse);
      s['attempts'].add({
        'blade': 1,
        'position': 1,
        'at': '2026-01-02',
        'manualMm': 12.0,
      });
      final summary = InspectionSummary(s);
      expect(summary.complete, isTrue);
      final html = InspectionReportPage(summary: summary).printableHtml();
      expect(html, contains('QC &lt;1&gt;'));
      expect(html, contains('12.000 mm'));
    },
  );
  test(
    'discovery filters unrelated tools and retains a supported name across partial advertisements',
    () {
      final t = Diagnostics();
      BleDevice dev(
        String id,
        String? name, [
        List<String> services = const [],
      ]) => BleDevice(deviceId: id, name: name, services: services);
      t.considerTool(dev('unknown', null));
      t.considerTool(dev('other', 'GLM 50-27 C', [boschService]));
      t.considerTool(dev('a', null, [boschService]));
      t.considerTool(dev('a', 'Bosch GLM 100-25 C'));
      t.considerTool(dev('a', null, [boschService]));
      expect(t.devices.keys, ['other', 'a']);
      expect(toolName(t.devices['a']!), 'Bosch GLM 100-25 C');
      t.dispose();
    },
  );
  test(
    'template copies contain independent configuration and no reading history',
    () {
      final initial = <String, dynamic>{
        'name': 'old',
        'machine': 'M1',
        'blades': 2,
        'positions': 8,
        'offsetMm': 73,
        'labels': {'1': 'Feed'},
        'angles': {'1': 45},
        'attempts': [1],
      };
      final copy = configurationOf(initial);
      copy['angles']['1'] = 90;
      expect(initial['angles']['1'], 45);
      expect(copy.containsKey('attempts'), isFalse);
      expect(copy.containsKey('name'), isFalse);
      expect(diagramLabel(copy, 1), '90°');
    },
  );
  testWidgets(
    'live-only capture, template reuse and diagram angles survive reopening',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('glm-setup-test-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sessions.json');
      final t = TestTool()..emitDistance(1.23);
      Future<void> wait(String label) async {
        for (var i = 0; i < 120 && find.text(label).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 30));
        }
        expect(find.text(label), findsWidgets);
      }

      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f.last);
        await tester.tap(f.last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        if (!t.busy) await tester.pumpAndSettle();
      }

      Future<void> press(String label) async {
        await wait(label);
        await tap(find.text(label));
      }

      Widget app() => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InspectionPage(tool: t, onConnect: () {}, storageFile: file),
          ),
        ),
      );
      await tester.pumpWidget(app());
      await press('Start inspection');
      await press('Quarter-turn survey');
      await tester.enterText(find.byType(TextFormField).first, 'Run A');
      await press('Start inspection');
      await wait('Capture new reading');
      expect(find.text('90°'), findsOneWidget);
      await press('Edit position');
      await tester.enterText(find.byType(TextFormField).at(0), 'Feed');
      await tester.enterText(find.byType(TextFormField).at(1), '12.5');
      await press('Save position');
      await wait('12.5°');
      await press('Inspection offset');
      await tester.enterText(find.byType(TextFormField), '75');
      await tap(find.byType(DropdownButtonFormField<String>).last);
      await tap(find.text('cm').last);
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '7.500',
      );
      await press('Save changes');
      await wait('7.500 cm for new captures');
      await press('Capture new reading');
      expect(find.text('Save reading'), findsNothing);
      t.emitDistance(.089);
      await tester.pump();

      await wait('1 of 8 cells recorded');
      await press('Capture new reading');
      expect(find.text('Save reading'), findsNothing);
      await press('Cancel');
      await press('Capture new reading');
      t.connectionRevision++;
      t.connected = false;
      t.update();
      await tester.pump();
      t.connected = true;
      t.update();
      await tester.pump();
      expect(find.text('Save reading'), findsNothing);
      final first = jsonDecode(file.readAsStringSync())[0];
      expect(first['attempts'].length, 1);
      expect(first['attempts'][0]['laser']['rawMeters'], .089);
      expect(first['attempts'][0]['laser']['offsetMillimeters'], 75);
      expect(first['attempts'][0]['laser']['driver'], 'bosch-glm');
      await tap(find.byTooltip('Inspection settings'));
      await press('Save setup as template');
      await tester.enterText(find.byType(TextFormField).first, 'Inlet survey');
      await press('Save template');
      await wait('Template saved: Inlet survey');
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app());
      await press('Start inspection');
      await press('Inlet survey');
      await tester.enterText(find.byType(TextFormField).first, '  run   A ');
      await press('Start inspection');
      expect(
        find.text('An inspection with this name already exists'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField).first, 'Run B');
      await press('Start inspection');
      await wait('0 of 8 cells recorded');
      final second = jsonDecode(file.readAsStringSync())[0];
      expect(second['angles']['1'], 12.5);
      expect(second['labels']['1'], 'Feed');
      expect(second['offsetMm'], 75);
      expect(second['attempts'], isEmpty);
      await press('Inspections');
      await press('Start inspection');
      await press('Run A');
      await tester.enterText(find.byType(TextFormField).first, 'Run C');
      await press('Start inspection');
      await wait('0 of 8 cells recorded');
      await tap(find.byTooltip('Inspection settings'));
      await press('Edit inspection details');
      await tester.enterText(find.byType(TextFormField).at(1), 'Vessel A');
      await press('Save changes');
      await wait('Vessel A');
      expect(jsonDecode(file.readAsStringSync())[0]['project'], 'Vessel A');
      await press('Inspections');
      await press('Run A');
      await tap(find.byTooltip('Reading options'));
      await press('Edit reading');
      await tester.enterText(find.byType(TextFormField).at(1), '7.4');
      await press('Save changes');
      await wait('89.000 mm raw - 74.000 mm offset = 15.000 mm');
      await press('Inspections');
      await press('Run A');
      await tap(find.byTooltip('View report'));
      final report = tester.widget<InspectionReportPage>(
        find.byType(InspectionReportPage),
      );
      expect(report.printableHtml(), contains('Feed · 12.5°'));
      expect(report.plainReport(), contains('15.000 mm'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(find.byTooltip('Reading options'));
      await press('Delete reading');
      await press('Cancel');
      await tap(find.byTooltip('Reading options'));
      await press('Delete reading');
      await press('Delete reading');
      await wait('0 of 8 cells recorded');
      await press('Enter manual reading');
      await tester.enterText(find.byType(TextFormField), '12.5');
      await press('Save manual reading');
      await wait('1 of 8 cells recorded');
      expect(
        (jsonDecode(file.readAsStringSync()) as List)
            .firstWhere((s) => s['name'] == 'Run A')['attempts']
            .last['manualMm'],
        12.5,
      );
      await tap(find.byType(DropdownButtonFormField<String>));
      await tap(find.text('cm').last);
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(find.textContaining('1.250 cm'), findsWidgets);
      final changedUnit = (jsonDecode(file.readAsStringSync()) as List)
          .firstWhere((s) => s['name'] == 'Run A');
      expect(changedUnit['unit'], 'cm');
      expect(changedUnit['attempts'].last['manualMm'], 12.5);
      await tap(find.byTooltip('Inspection settings'));
      await press('Delete inspection');
      await press('Cancel');
      expect((jsonDecode(file.readAsStringSync()) as List).length, 3);
      await tap(find.byTooltip('Inspection settings'));
      await press('Delete inspection');
      await press('Delete inspection');
      await wait('Inspection deleted');
      final remaining = jsonDecode(file.readAsStringSync()) as List;
      expect(remaining.length, 2);
      expect(remaining.any((s) => s['name'] == 'Run A'), isFalse);
      expect(File('${file.path}.templates.json').existsSync(), isTrue);
      await tester.pumpWidget(const SizedBox());
      t.dispose();
    },
  );
}
