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
        !t.assignmentPaused &&
        !t.bluetoothOff &&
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
    FocusScope.of(context).unfocus();
    if (!widget.tool.canPressMeasure || widget.tool.bluetoothOff) {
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
      if (mounted) {
        setState(
          () => message = widget.tool.captureIssue == null
              ? e.toString().replaceFirst('Bad state: ', '')
              : '',
        );
      }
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

  void changeUnit(String? next) {
    if (next == null || next == unit) return;
    final value = double.tryParse(controller.text.trim());
    setState(() {
      if (value != null && value.isFinite && value >= 0) {
        if (edited) preciseMm = toMillimeters(value, unit);
        if (preciseMm != null && preciseMm!.isFinite) {
          controller.text = distanceNumber(preciseMm!, next);
          edited = false;
        }
      }
      unit = next;
    });
  }

  void save() {
    if (measuring || !form.currentState!.validate()) return;
    final value = double.tryParse(controller.text.trim());
    Navigator.pop(context, <String, dynamic>{
      'offsetMm': value == null
          ? null
          : edited
          ? toMillimeters(value, unit)
          : preciseMm,
      'offsetUnit': unit,
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = widget.tool.canPressMeasure && !widget.tool.bluetoothOff;
    const fieldPadding = EdgeInsets.symmetric(horizontal: 12, vertical: 6);
    final valueField = TextFormField(
      controller: controller,
      enabled: !measuring,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(
        labelText: 'Offset',
        contentPadding: fieldPadding,
        hintText: 'Optional',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        suffixIcon: controller.text.isEmpty || measuring
            ? null
            : IconButton(
                tooltip: 'Clear offset',
                onPressed: () => setState(() {
                  controller.clear();
                  preciseMm = null;
                  edited = false;
                  message = '';
                }),
                icon: const Icon(Icons.clear, size: 19),
              ),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      onChanged: (_) => setState(() {
        edited = true;
        message = '';
      }),
      validator: (v) {
        if (v == null || v.trim().isEmpty) return null;
        final n = double.tryParse(v.trim());
        return n == null ||
                !n.isFinite ||
                n < 0 ||
                !toMillimeters(n, unit).isFinite
            ? 'Enter a non-negative distance'
            : null;
      },
    );
    final unitField = DropdownButtonFormField<String>(
      initialValue: unit,
      isExpanded: true,
      onTap: () => FocusScope.of(context).unfocus(),
      decoration: const InputDecoration(
        labelText: 'Offset unit',
        contentPadding: fieldPadding,
      ),
      items: [
        for (final u in inspectionUnits.keys)
          DropdownMenuItem(value: u, child: Text(u)),
      ],
      onChanged: measuring ? null : changeUnit,
    );
    final actions = Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 6,
      children: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: measuring ? null : save,
          child: const Text('Save changes'),
        ),
      ],
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final pinActions =
                constraints.maxHeight >=
                200 * MediaQuery.textScalerOf(context).scale(16) / 16;
            final compact = constraints.maxHeight < 400;
            final body = SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(20, compact ? 12 : 20, 20, 12),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Inspection offset',
                      style: theme.textTheme.titleLarge,
                    ),
                    if (!compact) ...[
                      const SizedBox(height: 6),
                      const Text(
                        'This value is subtracted from new readings only.',
                      ),
                    ],
                    SizedBox(height: compact ? 10 : 20),
                    LayoutBuilder(
                      builder: (context, box) {
                        final scale =
                            MediaQuery.textScalerOf(context).scale(16) / 16;
                        if (box.maxWidth < 310 * scale) {
                          return Column(
                            children: [
                              valueField,
                              const SizedBox(height: 18),
                              unitField,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: valueField),
                            const SizedBox(width: 12),
                            SizedBox(width: 132 * scale, child: unitField),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                    Text(
                      compact
                          ? 'For new readings only'
                          : 'Leave blank for raw distance. Enter 0 for direct clearance.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.tonalIcon(
                      onPressed: measuring || widget.tool.busy ? null : measure,
                      icon: Icon(ready ? Icons.straighten : Icons.bluetooth),
                      label: Text(
                        ready ? 'Measure offset' : 'Connect tool',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    if (measuring) const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                    Text(
                      widget.tool.captureIssue ??
                          (message.isNotEmpty
                              ? message
                              : ready
                              ? 'You can also use the button on the tool.'
                              : 'Connect to measure the offset with your tool.'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: widget.tool.captureIssue != null
                            ? theme.colorScheme.error
                            : null,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (!pinActions) ...[const SizedBox(height: 16), actions],
                  ],
                ),
              ),
            );
            if (!pinActions) return body;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(child: body),
                if (compact) const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: actions,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
