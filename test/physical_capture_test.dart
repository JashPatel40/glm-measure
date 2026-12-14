import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glm_measure/inspection_page.dart';
import 'package:glm_measure/measurement_history.dart';
import 'inspection_test.dart' show TestTool;

void main() {
  testWidgets(
    'physical readings queue, phone capture saves once, hidden inspections ignore readings',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('glm-physical-test-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/sessions.json');
      file.writeAsStringSync(
        jsonEncode([
          {
            'name': 'Physical test',
            'positions': 2,
            'blades': 1,
            'created': '2026-01-01',
            'offsetMm': 100,
            'unit': 'cm',
            'attempts': [],
          },
        ]),
      );
      final t = TestTool()..emitDistance(9);
      final history = <SavedMeasurement>[];
      Widget app(bool active) => MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: InspectionPage(
              tool: t,
              storageFile: file,
              active: active,
              onConnect: () {},
              onHistoryReading: history.add,
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 25; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
      }

      List<dynamic> rows() =>
          jsonDecode(file.readAsStringSync())[0]['attempts'];
      await tester.pumpWidget(app(true));
      await settle();
      await tester.tap(find.byType(LinearProgressIndicator).first);
      await tester.pumpAndSettle();
      expect(rows(), isEmpty);
      await tester.ensureVisible(find.text('Inspection offset'));
      await tester.tap(find.text('Inspection offset'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Measure offset'));
      await tester.pump();
      t.emitDistance(.1);
      await settle();
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '100.000',
      );
      expect(rows(), isEmpty);
      t.emitDistance(.11);
      await settle();
      expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '110.000',
      );
      expect(rows(), isEmpty);
      await tester.enterText(find.byType(TextFormField), '100');
      await tester.tap(find.text('Save changes'));
      await settle();
      expect(jsonDecode(file.readAsStringSync())[0]['offsetMm'], 100);
      expect(rows(), isEmpty);
      t.emitDistance(.123);
      t.emitDistance(.124);
      await settle();
      expect(rows().length, 2);
      expect(rows()[0]['laser']['offsetMillimeters'], 100);
      expect(rows()[1]['laser']['rawMeters'], .124);
      expect(rows()[1]['laser']['driver'], 'bosch-glm');
      t.update();
      await settle();
      expect(rows().length, 2);
      await tester.pumpWidget(app(false));
      t.emitDistance(.125);
      await settle();
      expect(rows().length, 2);
      await tester.pumpWidget(app(true));
      await tester.pump();
      t.update();
      await settle();
      expect(rows().length, 2);
      await tester.ensureVisible(find.text('Capture new reading'));
      await tester.tap(find.text('Capture new reading'));
      await tester.pump();
      t.emitDistance(.126);
      await settle();
      expect(rows().length, 3);
      await tester.ensureVisible(find.text('Next cell'));
      await tester.tap(find.text('Next cell'));
      await tester.pump();
      t.emitDistance(.127);
      await settle();
      expect(rows().length, 4);
      expect(rows().last['position'], 2);
      await tester.ensureVisible(find.byTooltip('View report'));
      await tester.tap(find.byTooltip('View report'));
      await tester.pumpAndSettle();
      t.emitDistance(.128);
      await settle();
      expect(rows().length, 4);
      expect(find.text('1.'), findsWidgets);
      expect(history.length, 6);
      expect(history.first.sourceLabel, contains('Offset'));
      expect(history.first.offsetMillimeters, isNull);
      expect(history[2].sourceLabel, contains('Physical test'));
      expect(history[2].offsetMillimeters, 100);
      expect(history.last.sourceLabel, contains('Position 2'));
      await tester.pumpWidget(const SizedBox());
      t.dispose();
    },
  );
}
