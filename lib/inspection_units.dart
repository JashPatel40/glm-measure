const inspectionUnits = <String, double>{
  'mm': 1,
  'cm': 10,
  'm': 1000,
  'in': 25.4,
  'ft': 304.8,
};
int decimalPlaces = 3;
String decimalNumber(num value) => value.toStringAsFixed(decimalPlaces);
String inspectionUnit(Map<String, dynamic> s) =>
    inspectionUnits.containsKey(s['unit']) ? s['unit'] as String : 'mm';
String offsetUnit(Map<String, dynamic> s) =>
    inspectionUnits.containsKey(s['offsetUnit'])
    ? s['offsetUnit'] as String
    : 'mm';
double toMillimeters(num value, String unit) => value * inspectionUnits[unit]!;
double fromMillimeters(num value, String unit) =>
    value / inspectionUnits[unit]!;
String distanceNumber(num mm, String unit) =>
    fromMillimeters(mm, unit).toStringAsFixed(decimalPlaces);
String distanceText(num? mm, String unit) =>
    mm == null ? '-' : '${distanceNumber(mm, unit)} $unit';
String normalizedInspectionName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
bool duplicateInspectionName(
  List<Map<String, dynamic>> sessions,
  String name, {
  int? except,
}) {
  final key = normalizedInspectionName(name);
  return sessions.asMap().entries.any(
    (e) =>
        e.key != except &&
        normalizedInspectionName(e.value['name'] as String) == key,
  );
}
