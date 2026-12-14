import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glm_measure/inspection_page.dart';
import 'package:glm_measure/inspection_report.dart';
import 'package:glm_measure/instrument_theme.dart';
import 'package:glm_measure/main.dart';
import 'package:glm_measure/measurement_history.dart';

import 'capture_test.dart' show packet, ready, readings;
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

  Future<void> enable(WidgetTester tester) async {
    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch));
    await waitFor(tester, () => state(tester).autoAdvance);
  }

  List attempts() => jsonDecode(file.readAsStringSync())[0]['attempts'] as List;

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
      expect(find.text('1 of 4 cells recorded'), findsOneWidget);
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
      tool.emitDistance(.117);
      await settleSave(tester);
      expect(attempts().length, 4);
      expect(find.textContaining('− manual   -0.200 mm'), findsOneWidget);
      expect(tester.getTopLeft(button), top);
      expect(button.hitTestable(), findsOneWidget);
      await enable(tester);
      await tester.pumpWidget(const SizedBox());
      tool = CountingTool();
      await open(tester, create: false);
      expect(state(tester).autoAdvance, isTrue);
      expect(find.textContaining('− manual   -0.200 mm'), findsOneWidget);
      expect(attempts().length, 4);
      expect(tool.writes, 0);
    },
  );

  testWidgets(
    'confirmed results advance once, ignore duplicates and stop at the final cell',
    (tester) async {
      await open(tester);
      await enable(tester);
      tool.receiveBoschFrame('glm', packet(ready));
      await tester.pump();
      expect(attempts(), isEmpty);
      for (var i = 0; i < 4; i++) {
        tool.receiveBoschFrame('glm', packet(readings[i]));
        await settleSave(tester);
        tool.receiveBoschFrame('glm', packet(readings[i]));
        await tester.pump();
        final expected = i == 3 ? 3 : i + 1;
        expect(
          (state(tester).blade, state(tester).position),
          (expected ~/ 2 + 1, expected % 2 + 1),
        );
        expect(attempts().length, i + 1);
        expect(history.rows.length, i + 1);
        expect(history.rows.first.id, attempts().last['id']);
      }
      expect(tool.writes, 0);
      expect(find.text('4 of 4 cells recorded'), findsOneWidget);
      expect(find.textContaining('All positions recorded'), findsOneWidget);
    },
  );

  testWidgets(
    'pending request locks position and cancelled response stays unassigned',
    (tester) async {
      await open(tester);
      await enable(tester);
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
      await enable(tester);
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
      await enable(tester);
      final blocker = Directory('${file.path}.tmp')..createSync();
      tool.emitDistance(.123);
      await waitFor(
        tester,
        () => find.text('Retry save').evaluate().isNotEmpty,
      );
      expect(attempts(), isEmpty);
      expect(state(tester).position, 1);
      expect(find.text('0 of 4 cells recorded'), findsOneWidget);
      blocker.deleteSync();
      await tester.tap(find.text('Retry save'));
      await settleSave(tester);
      expect(attempts().length, 1);
      expect(history.rows.length, 1);
      expect(state(tester).position, 2);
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
      await enable(tester);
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
      expect(find.text('0 of 32 cells recorded'), findsOneWidget);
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
      await tester.tap(find.byIcon(Icons.straighten).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Offset'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '75');
      await tester.pump();
      await tester.tap(find.text('Capture new reading'));
      await tester.pump();
      tool.emitDistance(.092);
      await tester.pumpAndSettle();
      expect(history.rows.single.resultMm, closeTo(17, 1e-9));
      expect(history.rows.single.inspectionId, isNull);
      await tester.enterText(find.byType(TextField), '95');
      await tester.pump();
      expect(find.text('17.000 mm'), findsWidgets);
      tool.emitDistance(.092);
      await tester.pumpAndSettle();
      expect(history.rows.map((r) => r.offsetMillimeters), [95, 75]);
      expect(find.text('-3.000 mm'), findsWidgets);
      expect(attempts(), isEmpty);
      expect(tool.writes, 1);
    },
  );

  test(
    'invalid verification cannot qualify a negative result for advancement',
    () {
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
    },
  );

  test('advance skips completed cells and never wraps', () {
    final summary = InspectionSummary({
      'blades': 2,
      'positions': 2,
      'attempts': [
        {'blade': 1, 'position': 2, 'manualMm': 2.0},
      ],
    });
    expect(summary.nextPending(1, 1), (2, 1));
    expect(summary.nextPending(2, 2), isNull);
  });
}
