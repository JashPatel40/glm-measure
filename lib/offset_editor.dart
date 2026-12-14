import 'package:flutter/material.dart';
import 'diagnostics.dart';
import 'inspection_units.dart';

class OffsetEditor extends StatefulWidget {
  const OffsetEditor({
    super.key,
    required this.tool,
    required this.setup,
    required this.onConnect,
  });
  final Diagnostics tool;
  final Map<String, dynamic> setup;
  final VoidCallback onConnect;
  @override
  State<OffsetEditor> createState() => _OffsetEditorState();
}

class _OffsetEditorState extends State<OffsetEditor> {
  final form = GlobalKey<FormState>();
  late final TextEditingController controller;
  late String unit;
  late int seen;
  bool measuring = false;
  String message = '';
  double? preciseMm;
  bool edited = false;
  @override
  void initState() {
    super.initState();
    unit = offsetUnit(widget.setup);
    preciseMm = (widget.setup['offsetMm'] as num?)?.toDouble();
    controller = TextEditingController(
      text: widget.setup['offsetMm'] == null
          ? ''
          : distanceNumber(widget.setup['offsetMm'], unit),
    );
    seen = widget.tool.readingRevision;
    widget.tool.addListener(changed);
  }

  void changed() {
    if (!mounted) return;
    final t = widget.tool;
    final fresh = t.readingRevision != seen;
    seen = t.readingRevision;
    if (fresh &&
        !measuring &&
        ModalRoute.of(context)?.isCurrent == true &&
        t.canPressMeasure &&
        t.lastMeters != null &&
        t.lastDeviceId == t.device?.deviceId) {
      fill(t.lastMeters!);
    } else {
      setState(() {});
    }
  }

  void fill(double meters) {
    setState(() {
      preciseMm = meters * 1000;
      edited = false;
      controller.text = distanceNumber(preciseMm!, unit);
      message = 'Device offset received. Save changes to apply it.';
    });
  }

  Future<void> measure() async {
    if (measuring) return;
    if (!widget.tool.canPressMeasure) {
      widget.onConnect();
      return;
    }
    setState(() {
      measuring = true;
      message = 'Measuring offset…';
    });
    try {
      final r = await widget.tool.requestMeasurement();
      if (mounted) fill(r.meters);
    } on MeasurementCancelled {
      if (mounted) setState(() => message = 'Measurement cancelled.');
    } catch (e) {
      if (mounted)
        setState(() => message = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => measuring = false);
    }
  }

  @override
  void dispose() {
    widget.tool.removeListener(changed);
    if (measuring) widget.tool.cancelMeasurement();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    title: const Text('Inspection offset'),
    content: SingleChildScrollView(
      child: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: controller,
              enabled: !measuring,
              decoration: InputDecoration(
                labelText: 'Offset',
                suffixText: unit,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {
                edited = true;
                message = 'Manual offset';
              }),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final n = double.tryParse(v);
                return n == null ||
                        !n.isFinite ||
                        n < 0 ||
                        !toMillimeters(n, unit).isFinite
                    ? 'Enter a non-negative distance'
                    : null;
              },
            ),
            DropdownButtonFormField<String>(
              initialValue: unit,
              decoration: const InputDecoration(labelText: 'Offset unit'),
              items: [
                for (final u in inspectionUnits.keys)
                  DropdownMenuItem(value: u, child: Text(u)),
              ],
              onChanged: measuring
                  ? null
                  : (u) {
                      if (u == null) return;
                      final n = double.tryParse(controller.text);
                      setState(() {
                        if (n != null && n.isFinite) {
                          if (edited) preciseMm = toMillimeters(n, unit);
                          controller.text = distanceNumber(
                            preciseMm ?? toMillimeters(n, unit),
                            u,
                          );
                          edited = false;
                        }
                        unit = u;
                      });
                    },
            ),
            const SizedBox(height: 16),
            FilledButton.tonalIcon(
              onPressed: measuring || widget.tool.busy ? null : measure,
              icon: const Icon(Icons.straighten),
              label: Text(
                widget.tool.canPressMeasure
                    ? 'Measure offset'
                    : 'Connect tool to measure offset',
              ),
            ),
            if (measuring) const LinearProgressIndicator(),
            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(message),
              ),
            const SizedBox(height: 12),
            const Text(
              'Enter the offset manually, tap Measure offset, or take a reading with the tool button while this dialog is open.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Applied to new captures only. Blank keeps raw distance; 0 records direct clearance.',
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: measuring
            ? null
            : () {
                if (!form.currentState!.validate()) return;
                final n = double.tryParse(controller.text.trim());
                Navigator.pop(context, <String, dynamic>{
                  'offsetMm': n == null
                      ? null
                      : edited
                      ? toMillimeters(n, unit)
                      : preciseMm,
                  'offsetUnit': unit,
                });
              },
        child: const Text('Save changes'),
      ),
    ],
  );
}
