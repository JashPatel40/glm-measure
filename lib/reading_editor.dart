import 'inspection_units.dart';
import 'package:flutter/material.dart';
import 'measurement_history.dart';

class ReadingMenu extends StatelessWidget {
  const ReadingMenu({super.key, required this.onSelected, this.enabled = true});
  final ValueChanged<String> onSelected;
  final bool enabled;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    enabled: enabled,
    tooltip: 'Reading options',
    onSelected: onSelected,
    itemBuilder: (_) => [
      const PopupMenuItem(
        value: 'edit',
        child: ListTile(
          leading: Icon(Icons.edit_outlined),
          title: Text('Edit reading'),
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: ListTile(
          iconColor: Theme.of(context).colorScheme.error,
          textColor: Theme.of(context).colorScheme.error,
          leading: const Icon(Icons.delete_outline),
          title: const Text('Delete reading'),
        ),
      ),
    ],
  );
}

Future<bool> confirmReadingDeletion(
  BuildContext context,
  String detail, {
  int count = 1,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(
          count == 1 ? 'Delete this reading?' : 'Delete $count readings?',
        ),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(count == 1 ? 'Delete reading' : 'Delete readings'),
          ),
        ],
      ),
    ) ??
    false;

class ReadingFields extends StatefulWidget {
  const ReadingFields({
    super.key,
    required this.title,
    required this.fields,
    this.textOnly = false,
    this.unit = 'mm',
    this.fieldUnits = const {},
    this.validateField,
    this.optional = const {},
    this.hint,
    this.submitLabel = 'Save changes',
  });
  final String title, submitLabel;
  final Map<String, String> fields;
  final String unit;
  final Map<String, String> fieldUnits;
  final String? Function(String field, String value)? validateField;
  final bool textOnly;
  final Set<String> optional;
  final String? hint;
  @override
  State<ReadingFields> createState() => _FieldsState();
}

class _FieldsState extends State<ReadingFields> {
  final key = GlobalKey<FormState>();
  final values = <String, String>{};
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    title: Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
    content: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.hint != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(widget.hint!),
            ),
          for (final f in widget.fields.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: TextFormField(
                initialValue: f.value,
                textInputAction: f.key == widget.fields.keys.last
                    ? TextInputAction.done
                    : TextInputAction.next,
                maxLength: widget.textOnly ? 80 : null,
                decoration: InputDecoration(
                  labelText: f.key,
                  suffixText: widget.textOnly
                      ? null
                      : (widget.fieldUnits[f.key] ?? widget.unit),
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
                keyboardType: widget.textOnly
                    ? TextInputType.text
                    : const TextInputType.numberWithOptions(decimal: true),
                validator: (input) {
                  final v = input?.trim() ?? '';
                  if (v.isEmpty)
                    return widget.optional.contains(f.key) ? null : 'Required';
                  final customError = widget.validateField?.call(f.key, v);
                  if (customError != null) return customError;
                  if (widget.textOnly) return null;
                  final n = double.tryParse(v);
                  return n != null &&
                          n.isFinite &&
                          n >= 0 &&
                          toMillimeters(
                            n,
                            widget.fieldUnits[f.key] ?? widget.unit,
                          ).isFinite
                      ? null
                      : 'Enter a finite, non-negative distance';
                },
                onSaved: (v) => values[f.key] = v!.trim(),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          if (key.currentState!.validate()) {
            key.currentState!.save();
            Navigator.pop(context, values);
          }
        },
        child: Text(widget.submitLabel),
      ),
    ],
  );
}

Future<SavedMeasurement?> editLaser(
  BuildContext context,
  SavedMeasurement r, {
  String displayUnit = 'mm',
  String appliedOffsetUnit = 'mm',
}) async {
  const distance = 'Laser distance', offset = 'Applied offset';
  final fields = await showDialog<Map<String, String>>(
    context: context,
    builder: (_) => ReadingFields(
      title: 'Edit laser reading',
      fieldUnits: {distance: displayUnit, offset: appliedOffsetUnit},
      fields: {
        distance: fromMillimeters(r.distanceMm, displayUnit).toString(),
        offset: r.offsetMillimeters == null
            ? ''
            : fromMillimeters(
                r.offsetMillimeters!,
                appliedOffsetUnit,
              ).toString(),
      },
      optional: const {offset},
      hint:
          'Instrument capture: ${distanceText(r.rawMeters * 1000, displayUnit)}. Leave offset blank for a raw distance, or enter 0 for a direct clearance.',
    ),
  );
  if (fields == null) return null;
  final edited = toMillimeters(double.parse(fields[distance]!), displayUnit);
  return SavedMeasurement(
    savedAt: r.savedAt,
    rawMeters: r.rawMeters,
    deviceId: r.deviceId,
    deviceName: r.deviceName,
    driver: r.driver,
    source: r.source,
    id: r.id,
    inspectionId: r.inspectionId,
    correctedMm: edited == r.rawMeters * 1000 ? null : edited,
    offsetMillimeters: fields[offset]!.isEmpty
        ? null
        : toMillimeters(double.parse(fields[offset]!), appliedOffsetUnit),
    unit: r.unit,
  );
}
