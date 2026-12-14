import 'inspection_units.dart';
import 'inspection_setup.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'measurement_history.dart';

String positionName(Map<String, dynamic> s, int p) => setupPositionName(s, p);
String localStamp(String stamp) =>
    DateTime.parse(stamp).toLocal().toString().split('.').first;

class InspectionCell {
  final attempts = <Map<String, dynamic>>[];
  SavedMeasurement? laser;
  bool negativeVerified = false;
  double? manual;
  void add(Map<String, dynamic> r) {
    attempts.add(r);
    if (r['laser'] != null) {
      laser = SavedMeasurement.fromJson(r['laser']);
      final stamp = r['negativeVerifiedAt'];
      negativeVerified = stamp is String && DateTime.tryParse(stamp) != null;
      // A new laser reading starts a fresh comparison: the earlier manual
      // reference stays in the attempts but is no longer the current one.
      manual = null;
    }
    if (r['manualMm'] != null) {
      manual = (r['manualMm'] as num).toDouble();
    }
  }

  double? get clearance =>
      laser?.offsetMillimeters == null ||
          (laser!.resultMm < 0 && !negativeVerified)
      ? null
      : laser!.resultMm;
  double? get difference =>
      clearance == null || manual == null ? null : clearance! - manual!;
  bool get measured => manual != null || clearance != null;
}

class InspectionSummary {
  InspectionSummary(this.session) {
    for (final r
        in (session['attempts'] as List).cast<Map<String, dynamic>>()) {
      cells
          .putIfAbsent((
            r['blade'] as int,
            r['position'] as int,
          ), InspectionCell.new)
          .add(r);
    }
  }
  final Map<String, dynamic> session;
  final cells = <(int, int), InspectionCell>{};
  int get total => (session['blades'] as int) * (session['positions'] as int);
  int get measured => cells.values.where((c) => c.measured).length;
  bool get complete => measured == total;

  (int, int)? nextPending(int blade, int position) {
    final count = session['positions'] as int;
    for (var i = (blade - 1) * count + position; i < total; i++) {
      final key = (i ~/ count + 1, i % count + 1);
      if (cells[key]?.measured != true) return key;
    }
    return null;
  }
}

class InspectionReportPage extends StatelessWidget {
  const InspectionReportPage({super.key, required this.summary});
  static bool _printing = false;
  final InspectionSummary summary;
  String get unit => inspectionUnit(summary.session);
  String mmText(num? mm) => distanceText(mm, unit);
  String attemptResult(Map<String, dynamic> r) {
    if (r['laser'] == null) return mmText(r['manualMm']);
    final l = SavedMeasurement.fromJson(r['laser']);
    return '${mmText(l.resultMeters * 1000)}${l.offsetMillimeters == null
        ? " (raw)"
        : l.resultMm < 0
        ? (DateTime.tryParse(r['negativeVerifiedAt']?.toString() ?? '') != null ? " (verified negative)" : " (awaiting verification)")
        : ""}';
  }

  List<Map<String, dynamic>> recent(InspectionCell? c, String type) => c == null
      ? []
      : c.attempts.reversed.where((r) => r[type] != null).take(3).toList();

  String range(Iterable<double?> source) {
    final values = source.nonNulls.toList()..sort();
    if (values.isEmpty) return '—';
    return '${distanceNumber(values.first, unit)} to ${mmText(values.last)}';
  }

  String details(Map<String, dynamic> row) {
    final date = localStamp(row['at']);
    final edited = row['editedAt'] == null
        ? ''
        : ' · edited ${localStamp(row['editedAt'])}';
    if (row['laser'] == null)
      return '$date · Manual ${mmText(row['manualMm'])}$edited';
    final l = SavedMeasurement.fromJson(row['laser']);
    return '$date · Result ${attemptResult(row)} | Capture ${mmText(l.rawMeters * 1000)}${l.correctedMm == null ? "" : " · corrected ${mmText(l.correctedMm)}"} · offset ${mmText(l.offsetMillimeters)}$edited';
  }

  String plainReport() {
    final s = summary.session, n = s['positions'] as int;
    final lines = [
      'ANFD clearance inspection',
      s['name'].toString(),
      if (inspectionIdentity(s).isNotEmpty) inspectionIdentity(s),
      'Started ${localStamp(s['created'])}',
      '${summary.complete ? "Complete" : "In progress"} · ${summary.measured}/${summary.total} cells with clearance',
      'Laser clearance range: ${range(summary.cells.values.map((c) => c.clearance))}',
      'Manual clearance range: ${range(summary.cells.values.map((c) => c.manual))}',
      'Difference = laser clearance minus manual reference.',
    ];
    for (var b = 1; b <= s['blades']; b++) {
      lines.add('\nBlade $b');
      for (var p = 1; p <= n; p++) {
        final c = summary.cells[(b, p)];
        lines.add(
          'P$p · ${positionName(s, p)} | Laser ${mmText(c?.clearance)} | Manual ${mmText(c?.manual)} | Difference ${mmText(c?.difference)}',
        );
        if (c == null) {
          lines.add('Pending');
        } else {
          lines.add('Attempts: ${c.attempts.length}');
          lines.add(
            'Laser readings: ${recent(c, "laser").map(attemptResult).join(" / ")}',
          );
          lines.add(
            'Manual readings: ${recent(c, "manualMm").map(attemptResult).join(" / ")}',
          );
          lines.addAll(c.attempts.map(details));
        }
      }
    }
    return lines.join('\n');
  }

  String printableHtml() {
    String esc(Object? v) => const HtmlEscape().convert(v?.toString() ?? '');
    final s = summary.session;
    String readings(InspectionCell? cell, String type) {
      final rows = recent(cell, type);
      if (rows.isEmpty) return '<span class="muted">—</span>';
      return '<ol class="readings">' +
          rows.map((r) => '<li>${esc(attemptResult(r))}</li>').join() +
          '</ol>';
    }

    final html = StringBuffer(
      '''<!doctype html><html><head><meta charset="utf-8"><style>
      @page{size:A4;margin:16mm 14mm}
      *{box-sizing:border-box}
      body{font:10pt Arial,sans-serif;color:#202b33;margin:0;line-height:1.4}
      .brand{font-size:9pt;font-weight:700;letter-spacing:1px;color:#46616a;margin-bottom:6px}
      h1{font-size:22pt;line-height:1.2;margin:0 0 6px}
      .subtitle{font-size:11pt;color:#52616a;margin:0 0 18px}
      .meta{width:100%;border-top:2px solid #254d56;border-bottom:1px solid #ced7da;margin:14px 0}
      .meta td{padding:9px 0;width:50%;vertical-align:top;border:0}
      .label{display:block;font-size:8pt;color:#61717a;text-transform:uppercase;letter-spacing:.5px}
      .note,.footer{font-size:8.5pt;color:#61717a}
      h2{font-size:13pt;margin:22px 0 8px;break-after:avoid}
      table.results{border-collapse:collapse;width:100%;table-layout:fixed}
      .results th{font-size:9pt;text-align:left;background:#edf2f3;border-bottom:2px solid #b7c7cb;padding:9px 8px}
      .results td{border-bottom:1px solid #dce3e5;padding:10px 8px;vertical-align:top}
      .results th:first-child{width:24%}
      .results th:nth-child(2),.results th:nth-child(3){width:24%}
      .results th:nth-child(4){width:16%}
      .results th:last-child{width:12%}
      .results tbody tr:nth-child(even){background:#f6f8f9}
      .results td:first-child{font-weight:600}
      .results td:last-child,.results th:last-child{text-align:center}
      .readings{padding-left:17px;margin:0}
      .readings li{padding:0 0 4px 3px;font-variant-numeric:tabular-nums;white-space:nowrap}
      .readings li::marker{color:#7b8b92;font-size:8pt}
      .readings li:first-child{font-weight:700;color:#254d56}
      .muted{color:#89969c}
      tr{break-inside:avoid}thead{display:table-header-group}
      .footer{border-top:1px solid #ced7da;margin-top:20px;padding-top:9px}
    </style></head><body><div class="brand">SENDME MEASURE</div>''',
    );
    html.write(
      '<h1>${esc(s['name'])}</h1><p class="subtitle">ANFD inspection report</p>',
    );
    html.write(
      '<table class="meta"><tr><td><span class="label">Project / machine</span>${esc(inspectionIdentity(s).isEmpty ? 'Not specified' : inspectionIdentity(s))}</td><td><span class="label">Started</span>${esc(localStamp(s['created']))}</td></tr><tr><td><span class="label">Progress</span>${summary.measured} / ${summary.total} positions recorded · ${summary.complete ? "Complete" : "In progress"}</td><td><span class="label">Measurement unit</span>${esc(unit)}</td></tr></table>',
    );
    html.write(
      '<p class="note"><b>How to read:</b> Laser clearance = captured distance minus offset. Manual clearance = direct manual measurement. Bold values are the newest readings in each column. Raw laser distances are not clearances; a dash indicates no reading or no valid comparison.</p>',
    );
    for (var b = 1; b <= s['blades']; b++) {
      html.write(
        '<h2>Blade $b</h2><table class="results"><thead><tr><th>Position</th><th>Laser clearance</th><th>Manual clearance</th><th>Difference<br>(newest)</th><th>Attempts</th></tr></thead><tbody>',
      );
      for (var p = 1; p <= s['positions']; p++) {
        final c = summary.cells[(b, p)];
        html.write(
          '<tr><td>${esc(positionName(s, p))}</td><td>${readings(c, "laser")}</td><td>${readings(c, "manualMm")}</td><td>${esc(mmText(c?.difference))}</td><td>${c?.attempts.length ?? 0}</td></tr>',
        );
      }
      html.write('</tbody></table>');
    }
    html.write(
      '<p class="footer">Difference = most recent laser clearance − most recent manual reference. Attempts counts all saved readings at that position. Full reading history is available in the app.</p></body></html>',
    );
    return html.toString();
  }

  Future<void> printReport(BuildContext context) async {
    if (_printing) return;
    _printing = true;
    try {
      await const MethodChannel('glm_measure/report').invokeMethod<void>(
        'print',
        {'title': 'ANFD - ${summary.session['name']}', 'html': printableHtml()},
      );
    } on Exception {
      if (context.mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open Android print preview.'),
          ),
        );
    } finally {
      _printing = false;
    }
  }

  Widget readingPoint(
    BuildContext context,
    Map<String, dynamic> row,
    int number,
  ) {
    final laser = row['laser'] == null
        ? null
        : SavedMeasurement.fromJson(row['laser']);
    final type = laser == null
        ? 'Manual'
        : laser.offsetMillimeters == null
        ? 'Laser · raw'
        : 'Laser';
    Widget detail(String label, num? value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
            Text(mmText(value), style: Theme.of(context).textTheme.titleSmall),
          ],
        ),
      ),
    );
    return ExpansionTile(
      key: ValueKey('reading-${row['at']}-$number'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      leading: Text('$number.', style: Theme.of(context).textTheme.titleMedium),
      title: Text(
        attemptResult(row),
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '$type · ${localStamp(row['at'])}${row['editedAt'] == null ? "" : " · edited"}',
      ),
      children: [
        if (laser != null) ...[
          detail('Raw distance', laser.rawMeters * 1000),
          if (laser.correctedMm != null)
            detail('Corrected distance', laser.correctedMm),
          if (laser.offsetMillimeters != null)
            detail('Applied offset', laser.offsetMillimeters),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              laser.offsetMillimeters == null
                  ? 'No offset applied'
                  : '${mmText(laser.distanceMm)} − ${mmText(laser.offsetMillimeters)} = ${mmText(laser.resultMeters * 1000)}',
            ),
          ),
        ] else
          const Align(
            alignment: Alignment.centerLeft,
            child: Text('Manually entered clearance'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = summary.session, n = s['positions'] as int, t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Inspection report'),
        actions: [
          IconButton(
            tooltip: 'Copy full report',
            icon: const Icon(Icons.copy_all_outlined),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: plainReport()));
              if (context.mounted)
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Full report copied')),
                );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              itemCount: summary.total + 1,
              itemBuilder: (context, index) {
                if (index == 0)
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xff123b42),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              summary.complete ? 'Complete' : 'In progress',
                              style: const TextStyle(color: Color(0xffa5ead8)),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              s['name'],
                              style: t.textTheme.headlineMedium?.copyWith(
                                color: Colors.white,
                              ),
                            ),
                            if (inspectionIdentity(s).isNotEmpty)
                              Text(
                                inspectionIdentity(s),
                                style: const TextStyle(color: Colors.white),
                              ),
                            const SizedBox(height: 16),
                            Text(
                              '${summary.measured} / ${summary.total} cells with clearance',
                              style: const TextStyle(color: Colors.white),
                            ),
                            const SizedBox(height: 6),
                            LinearProgressIndicator(
                              value: summary.measured / summary.total,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.tonalIcon(
                        onPressed: () => printReport(context),
                        icon: const Icon(Icons.print_outlined),
                        label: const Text('Print / Save as PDF'),
                      ),
                      const SizedBox(height: 12),
                      Text('Started ${localStamp(s['created'])}'),
                      const SizedBox(height: 12),
                      Text(
                        'Device clearance range',
                        style: t.textTheme.titleSmall,
                      ),
                      Text(range(summary.cells.values.map((c) => c.clearance))),
                      const SizedBox(height: 10),
                      Text(
                        'Manual clearance range',
                        style: t.textTheme.titleSmall,
                      ),
                      Text(range(summary.cells.values.map((c) => c.manual))),
                      const SizedBox(height: 14),
                      Text(
                        'Tap a reading to see its calculation.',
                        style: t.textTheme.bodySmall,
                      ),
                    ],
                  );
                final b = (index - 1) ~/ n + 1,
                    p = (index - 1) % n + 1,
                    c = summary.cells[(b, p)];
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (p == 1)
                      Padding(
                        padding: const EdgeInsets.only(top: 22, bottom: 6),
                        child: Text('Blade $b', style: t.textTheme.titleLarge),
                      ),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              positionName(s, p),
                              style: t.textTheme.titleMedium,
                            ),
                            Text(
                              'Attempts: ${c?.attempts.length ?? 0}',
                              style: t.textTheme.bodySmall,
                            ),
                            if (c == null)
                              const Padding(
                                padding: EdgeInsets.only(top: 12),
                                child: Text('Awaiting reading'),
                              ),
                            if (c?.difference != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  'Difference: ${mmText(c!.difference)}',
                                ),
                              ),
                            if (c != null)
                              for (final entry
                                  in c.attempts.reversed
                                      .take(20)
                                      .toList()
                                      .asMap()
                                      .entries)
                                readingPoint(
                                  context,
                                  entry.value,
                                  entry.key + 1,
                                ),
                            if (c != null && c.attempts.length > 20)
                              TextButton(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(
                                    builder: (ctx) => Scaffold(
                                      appBar: AppBar(
                                        title: Text(positionName(s, p)),
                                      ),
                                      body: ListView.builder(
                                        itemCount: c.attempts.length,
                                        itemBuilder: (_, i) => readingPoint(
                                          ctx,
                                          c.attempts[c.attempts.length - 1 - i],
                                          i + 1,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                child: const Text('View all attempts'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
