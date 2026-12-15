import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glm_measure/inspection_page.dart';
import 'package:glm_measure/inspection_report.dart';
import 'package:glm_measure/instrument_theme.dart';
import 'package:glm_measure/main.dart';
import 'package:glm_measure/measurement_history.dart';

import 'capture_test.dart' show packet, ready, readings, resultWithLength;
import 'inspection_test.dart' show TestTool;
import 'widget_test.dart' show TestHistory;

class CountingTool extends TestTool {
  int writes = 0;
  @override
  Future<void> writeMeasureKey() async {
    writes++;
  }
}

class FailingHistory extends TestHistory {
  FailingHistory() : super([]);
  bool fail = true;
  @override
  Future<void> save(List<SavedMeasurement> entries) async {
    if (fail) throw const FileSystemException('Test failure');
    await super.save(entries);
  }
}

void main() {
  late Directory dir;
  late File file;
  late CountingTool tool;
  late TestHistory history;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('glm-inspection-flow-');
    file = File('${dir.path}/sessions.json');
    history = TestHistory([]);
    tool = CountingTool();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  InspectionPageState state(WidgetTester tester) =>
      tester.state<InspectionPageState>(find.byType(InspectionPage));
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(done(), isTrue);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    int positions = 2,
    int? offset = 100,
    bool create = true,
    Brightness brightness = Brightness.light,
  }) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    if (create)
      file.writeAsStringSync(
        jsonEncode([
          {
            'id': 'fixture',
            'name': 'Fixture',
            'blades': 2,
            'positions': positions,
            'offsetMm': offset,
            'created': '2026-12-01',
            'attempts': [],
          },
        ]),
      );
    await tester.pumpWidget(
      MaterialApp(
        theme: instrumentTheme(brightness),
        home: DiagnosticPage(
          tool: tool,
          history: history,
          inspectionFile: file,
        ),
      ),
    );
    await waitFor(tester, () => find.text('Fixture').evaluate().isNotEmpty);
    await tester.tap(find.text('Fixture'));
    await tester.pumpAndSettle();
  }

  Future<void> settleSave(WidgetTester tester) async {
    await waitFor(
      tester,
      () => !state(tester).controlsLocked && !state(tester).savingCapture,
    );
  }

  List attempts() => jsonDecode(file.readAsStringSync())[0]['attempts'] as List;

  testWidgets(
    'raw distance is read-only and offset changes apply to future readings',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      await open(tester, offset: null);
      tool.emitDistance(.092);
      await settleSave(tester);
      final raw = find.text('Raw distance');
      await tester.tap(raw);
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(tool.writes, 0);
      await tester.tap(find.text('Inspection offset'));
      await tester.pumpAndSettle();
      final field = find.byType(TextFormField);
      final unit = find.byType(DropdownButtonFormField<String>).last;
      expect(
        tester.getRect(field).right + 8,
        lessThanOrEqualTo(tester.getRect(unit).left),
      );
      await tester.enterText(field, '75');
      await tester.tap(find.text('Save changes'));
      await settleSave(tester);
      expect(attempts().single['laser']['offsetMillimeters'], isNull);
      tool.emitDistance(.092);
      await settleSave(tester);
      expect(attempts().last['laser']['offsetMillimeters'], 75);
      expect(find.text('17.000 mm'), findsWidgets);
      await tester.tap(find.textContaining('Raw distance 92.000 mm'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      await tester.tap(find.text('Inspection offset'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear offset'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await settleSave(tester);
      expect(find.text('Off'), findsOneWidget);
      expect(attempts().last['laser']['offsetMillimeters'], 75);
      expect(history.rows.length, 2);
    },
  );

  testWidgets(
    'offset fields stay separate with large text, keyboard and validation',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, brightness: Brightness.dark);
      await tester.tap(find.text('Inspection offset'));
      await tester.pumpAndSettle();
      final field = find.byType(TextFormField);
      final unit = find.byType(DropdownButtonFormField<String>).last;
      await tester.enterText(field, '-1');
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      expect(find.text('Enter a non-negative distance'), findsOneWidget);
      expect(
        tester.getRect(field).bottom + 14,
        lessThanOrEqualTo(tester.getRect(unit).top),
      );
      expect(find.text('Save changes').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(field, findsOneWidget);
      await tester.enterText(field, '0');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      tester.view.resetViewInsets();
      await settleSave(tester);
      expect(jsonDecode(file.readAsStringSync())[0]['offsetMm'], 0);
      expect(attempts(), isEmpty);
      expect(tool.writes, 0);
    },
  );

  testWidgets(
    'retakes keep precision, manual comparison, history and fixed action across restart',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      await open(tester);
      final button = find.text('Capture new reading');
      final top = tester.getTopLeft(button);
      expect(button.hitTestable(), findsOneWidget);
      expect(find.text('Save reading'), findsNothing);
      tool.emitDistance(.117123456);
      await settleSave(tester);
      tool.emitDistance(.117123456);
      await settleSave(tester);
      expect(history.rows.length, 2);
      expect(attempts().length, 2);
      expect(attempts().first['laser']['rawMeters'], .117123456);
      expect(attempts().first['laser']['offsetMillimeters'], 100);
      expect(state(tester).position, 1);
      expect(find.text('1 of 4 recorded'), findsOneWidget);
      await tester.ensureVisible(find.text('Enter manual reading'));
      await tester.tap(find.text('Enter manual reading'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '-1');
      await tester.tap(find.text('Save manual reading'));
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a finite, non-negative distance'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField), '17.2');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save manual reading'));
      await tester.pumpAndSettle();
      await settleSave(tester);
      expect(find.textContaining('− manual   -0.077 mm'), findsOneWidget);
      // A new laser reading clears the current manual reference.
      tool.emitDistance(.117);
      await settleSave(tester);
      expect(attempts().length, 4);
      expect(find.textContaining('− manual'), findsNothing);
      await tester.tap(find.text('Enter manual reading'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '17.2');
      await tester.tap(find.text('Save manual reading'));
      await tester.pumpAndSettle();
      await settleSave(tester);
      expect(attempts().length, 5);
      expect(find.textContaining('− manual   -0.200 mm'), findsOneWidget);
      expect(tester.getTopLeft(button), top);
      expect(button.hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      tool = CountingTool();
      await open(tester, create: false);
      expect(find.byType(Switch), findsNothing);
      expect(find.textContaining('− manual   -0.200 mm'), findsOneWidget);
      expect(attempts().length, 5);
      expect(tool.writes, 0);
    },
  );

  testWidgets(
    'device retakes stay on the selected cell even with the old preference enabled',
    (tester) async {
      File(
        '${file.path}.preferences.json',
      ).writeAsStringSync('[{"autoAdvance":true}]');
      await open(tester);
      tool.receiveBoschFrame('glm', packet(ready));
      await tester.pump();
      expect(attempts(), isEmpty);
      for (var i = 0; i < 4; i++) {
        tool.receiveBoschFrame('glm', packet(readings[i]));
        await settleSave(tester);
        tool.receiveBoschFrame('glm', packet(readings[i]));
        await tester.pump();
        expect((state(tester).blade, state(tester).position), (1, 1));
        expect(attempts().length, i + 1);
        expect(history.rows.length, i + 1);
        expect(history.rows.first.id, attempts().last['id']);
      }
      expect(tool.writes, 0);
      expect(find.text('1 of 4 recorded'), findsOneWidget);
      await tester.tap(find.text('Next cell'));
      await tester.pumpAndSettle();
      expect(state(tester).position, 2);
    },
  );

  testWidgets(
    'short and silent captures unlock retry without saving an attempt',
    (tester) async {
      await open(tester);
      final capture = find.text('Capture new reading');
      await tester.tap(capture);
      await tester.pump();
      tool.receiveBoschFrame('glm', resultWithLength(.05));
      await tester.pumpAndSettle();
      expect(find.textContaining('Target too close'), findsOneWidget);
      await tester.tap(capture);
      await tester.pump(const Duration(seconds: 4));
      expect(tool.requestPending, isTrue);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.textContaining('80 mm minimum'), findsOneWidget);
      await tester.pump(const Duration(seconds: 11));
      expect(find.textContaining('80 mm minimum'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('80 mm minimum'), findsNothing);
      expect(tool.assignmentPaused, isTrue);
      expect(attempts(), isEmpty);
      expect(history.rows, isEmpty);
      await tester.tap(capture);
      await tester.pump();
      tool.receiveBoschFrame('glm', packet(readings.first));
      await settleSave(tester);
      expect(attempts(), hasLength(1));
      expect(history.rows, hasLength(1));
      expect(tool.writes, 3);
    },
  );

  testWidgets(
    'offset error disappears twelve seconds after the latest failure',
    (tester) async {
      await open(tester);
      await tester.tap(find.text('Inspection offset'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Measure offset'));
        await tester.pump();
        tool.receiveBoschFrame('glm', resultWithLength(.05));
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 7));
        expect(find.textContaining('Target too close'), findsWidgets);
      }
      await tester.pump(const Duration(seconds: 5));
      expect(find.textContaining('Target too close'), findsNothing);
      expect(find.text('Measure offset').hitTestable(), findsOneWidget);
      expect(history.rows, isEmpty);
    },
  );

  testWidgets(
    'pending request locks position and cancelled response stays unassigned',
    (tester) async {
      await open(tester);
      await tester.tap(find.text('Capture new reading'));
      await tester.pump();
      expect(tool.writes, 1);
      await tester.tap(find.text('Next cell'));
      await tester.pump();
      expect(state(tester).position, 1);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next cell'));
      await tester.pump();
      tool.emitDistance(.125);
      await tester.pumpAndSettle();
      expect(attempts(), isEmpty);
      expect(history.rows.single.inspectionId, isNull);
      expect(state(tester).position, 2);
      expect(tool.writes, 1);
    },
  );

  testWidgets(
    'failed history write holds selection and retry stores the same id once',
    (tester) async {
      final failing = FailingHistory();
      history = failing;
      await open(tester);
      tool.emitDistance(.123);
      await settleSave(tester);
      expect(state(tester).position, 1);
      expect(history.rows, isEmpty);
      expect(attempts().length, 1);
      failing.fail = false;
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(history.rows.single.id, attempts().single['id']);
      expect(attempts().length, 1);
    },
  );

  testWidgets(
    'failed inspection snapshot stays pending and retries without duplication',
    (tester) async {
      await open(tester);
      final blocker = Directory('${file.path}.tmp')..createSync();
      tool.emitDistance(.123);
      await waitFor(
        tester,
        () => find.text('Retry save').evaluate().isNotEmpty,
      );
      expect(attempts(), isEmpty);
      expect(state(tester).position, 1);
      expect(find.text('0 of 4 recorded'), findsOneWidget);
      blocker.deleteSync();
      await tester.tap(find.text('Retry save'));
      await settleSave(tester);
      expect(attempts().length, 1);
      expect(history.rows.length, 1);
      expect(state(tester).position, 1);
    },
  );

  testWidgets(
    'raw and unverified results stay put, custom grid remains selectable',
    (tester) async {
      await open(
        tester,
        positions: 16,
        offset: null,
        brightness: Brightness.dark,
      );
      tool.emitDistance(.12);
      await settleSave(tester);
      expect(state(tester).position, 1);
      await tester.ensureVisible(find.text('12'));
      await tester.tap(find.text('12'));
      await tester.pumpAndSettle();
      expect(state(tester).position, 12);
      await tester.runAsync(
        () => state(tester).updateSession({'offsetMm': 150}),
      );
      await tester.pump();
      tool.emitDistance(.12);
      await waitFor(
        tester,
        () => find.text('Review later').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('Review later'));
      await tester.pumpAndSettle();
      expect(state(tester).position, 12);
      expect(find.text('0 of 32 recorded'), findsOneWidget);
      expect(attempts().length, 2);
    },
  );

  testWidgets(
    'small screens, large text and landscape keep capture accessible',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      tester.platformDispatcher.textScaleFactorTestValue = 1.35;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(tester, positions: 12, brightness: Brightness.dark);
      expect(find.text('Capture new reading').hitTestable(), findsOneWidget);
      await tester.ensureVisible(find.text('6'));
      await tester.tap(find.text('6'));
      await tester.pumpAndSettle();
      expect(state(tester).position, 6);
      await tester.ensureVisible(find.text('Enter manual reading'));
      await tester.tap(find.text('Enter manual reading'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(TextFormField));
      await tester.enterText(find.byType(TextFormField), '17.2');
      expect(find.text('Save manual reading').hitTestable(), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(740, 360);
      await tester.pumpAndSettle();
      expect(find.text('Capture new reading').hitTestable(), findsOneWidget);
      expect(state(tester).position, 6);
      expect(tool.writes, 0);
    },
  );

  testWidgets(
    'general captures use their original offset and stay out of hidden inspections',
    (tester) async {
      await open(tester);
      tool.emitDistance(.145);
      await settleSave(tester);
      await tester.tap(find.byIcon(Icons.straighten).first);
      await tester.pumpAndSettle();
      expect(find.text('Recent measurements'), findsNothing);
      expect(find.text('View all'), findsNothing);
      expect(find.text('Waiting for a fresh reading'), findsOneWidget);
      expect(find.text('45.000 mm'), findsNothing);
      await tester.tap(find.text('Offset'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '75');
      await tester.pump();
      await tester.tap(find.text('Capture new reading'));
      await tester.pump();
      tool.emitDistance(.092);
      await tester.pumpAndSettle();
      expect(history.rows.first.resultMm, closeTo(17, 1e-9));
      expect(history.rows.first.inspectionId, isNull);
      await tester.enterText(find.byType(TextField), '95');
      await tester.pump();
      expect(find.text('17.000 mm'), findsWidgets);
      tool.emitDistance(.092);
      await tester.pumpAndSettle();
      expect(history.rows.map((r) => r.offsetMillimeters), [95, 75, 100]);
      expect(find.text('-3.000 mm'), findsOneWidget);
      expect(find.text('17.000 mm'), findsNothing);
      expect(attempts(), hasLength(1));
      expect(tool.writes, 1);
    },
  );

  test('invalid verification leaves a negative result incomplete', () {
    final cell = InspectionCell()
      ..add({
        'laser': SavedMeasurement(
          savedAt: DateTime(2026),
          rawMeters: .09,
          offsetMillimeters: 95,
          unit: 'mm',
        ).toJson(),
        'negativeVerifiedAt': 'invalid',
      });
    expect(cell.clearance, isNull);
    expect(cell.measured, isFalse);
  });
}
