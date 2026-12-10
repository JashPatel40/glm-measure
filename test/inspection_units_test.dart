import 'package:flutter_test/flutter_test.dart';
import 'package:glm_measure/inspection_units.dart';
import 'package:glm_measure/inspection_setup.dart';
import 'package:glm_measure/inspection_report.dart';
import 'package:glm_measure/measurement_history.dart';

void main() {
  test('readings round to exactly three decimals in every unit', () {
    expect(distanceText(12.34567, 'mm'), '12.346 mm');
    expect(distanceText(12.34512, 'mm'), '12.345 mm');
    expect(distanceText(10, 'mm'), '10.000 mm');
    expect(distanceText(-12.34567, 'mm'), '-12.346 mm');
    for (final u in inspectionUnits.keys) {
      expect(distanceNumber(123.456789, u), matches(RegExp(r'^-?\d+\.\d{3}$')));
    }
  });

  test(
    'units convert mixed offset and display without changing physical distance',
    () {
      final offset = toMillimeters(10, 'cm');
      expect(offset, 100);
      expect(distanceText(123 - offset, 'cm'), '2.300 cm');
      expect(distanceText(123 - offset, 'm'), '0.023 m');
      for (final u in inspectionUnits.keys) {
        expect(
          toMillimeters(fromMillimeters(123.456, u), u),
          closeTo(123.456, 1e-10),
        );
      }
      expect(inspectionUnit({}), 'mm');
      expect(offsetUnit({}), 'mm');
    },
  );
  test('names ignore case and repeated spaces, allow unchanged rename', () {
    final rows = <Map<String, dynamic>>[
      {'name': 'Tank A'},
    ];
    expect(duplicateInspectionName(rows, ' tank   a '), isTrue);
    expect(duplicateInspectionName(rows, 'Tank A', except: 0), isFalse);
    expect(duplicateInspectionName(rows, 'Tank B'), isFalse);
  });
  test('standard template includes all eight angles and copied units', () {
    final s = builtInSetups.first;
    expect((s['angles'] as Map).values.toList(), [
      0,
      45,
      90,
      135,
      180,
      225,
      270,
      315,
    ]);
    expect(
      configurationOf({...s, 'unit': 'cm', 'offsetUnit': 'in'})['offsetUnit'],
      'in',
    );
  });
  test(
    'print summary shows latest three values per type and complete attempt count',
    () {
      final attempts = <Map<String, dynamic>>[];
      for (var i = 1; i <= 4; i++) {
        attempts.add({
          'blade': 1,
          'position': 1,
          'at': '2026-01-01T00:00:0$i',
          'laser': SavedMeasurement(
            savedAt: DateTime(2026),
            rawMeters: (100 + i) / 1000,
            offsetMillimeters: 100,
            unit: 'mm',
          ).toJson(),
        });
      }
      attempts.add({
        'blade': 1,
        'position': 1,
        'at': '2026-01-01T00:00:05',
        'manualMm': 2.5,
      });
      final report = InspectionReportPage(
        summary: InspectionSummary({
          'name': 'Tank <A>',
          'created': '2026-01-01',
          'positions': 1,
          'blades': 1,
          'unit': 'cm',
          'attempts': attempts,
        }),
      );
      final html = report.printableHtml();
      final table = html.split('Reading history').first;
      expect(
        table,
        contains('<li>0.400 cm</li><li>0.300 cm</li><li>0.200 cm</li>'),
      );
      expect(html.toLowerCase(), isNot(contains('latest 3')));
      expect(table, contains('0.250 cm'));
      expect(table, contains('<td>5</td>'));
      expect(table, contains('Tank &lt;A&gt;'));
      expect(table, isNot(contains('0.100 cm')));
      expect(report.plainReport(), contains('Attempts: 5'));
    },
  );
}
