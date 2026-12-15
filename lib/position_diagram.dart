import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'inspection_setup.dart';
import 'inspection_report.dart';

class PositionDiagram extends StatelessWidget {
  const PositionDiagram({
    super.key,
    required this.summary,
    required this.blade,
    required this.position,
    required this.onSelect,
    required this.onEdit,
  });
  final InspectionSummary summary;
  final int blade, position;
  final ValueChanged<int>? onSelect, onEdit;

  @override
  Widget build(BuildContext context) {
    final s = summary.session;
    final count = s['positions'] as int;
    final colors = Theme.of(context).colorScheme;
    final circular = count <= 12;
    Widget marker(int i) {
      final cell = summary.cells[(blade, i)];
      final selected = position == i;
      final warning =
          cell?.laser != null &&
          cell!.laser!.resultMm < 0 &&
          !cell.negativeVerified;
      final hasManual = cell?.manual != null;
      final hasDevice = cell?.laser != null;
      final recorded = cell?.measured == true;
      final ink = selected
          ? colors.onPrimary
          : warning
          ? colors.error
          : recorded
          ? colors.onPrimaryContainer
          : colors.onSurface;
      final shape = circular
          ? const CircleBorder()
          : RoundedRectangleBorder(borderRadius: BorderRadius.circular(8));
      final label = setupPositionName(s, i);
      return Semantics(
        selected: selected,
        button: true,
        label: [
          label,
          if (selected) 'selected',
          if (hasDevice) 'device',
          if (hasManual) 'manual',
          if (warning) 'verify negative',
          recorded ? 'recorded' : 'pending',
        ].join(', '),
        child: Material(
          color: selected
              ? colors.primary
              : warning
              ? colors.errorContainer
              : recorded
              ? colors.primaryContainer
              : colors.surface,
          shape: shape.copyWith(
            side: BorderSide(
              width: selected ? 2 : 1,
              color: selected ? colors.primary : colors.outlineVariant,
            ),
          ),
          child: InkWell(
            customBorder: shape,
            onTap: onSelect == null
                ? null
                : () => selected ? onEdit!(i) : onSelect!(i),
            onLongPress: onEdit == null ? null : () => onEdit!(i),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        diagramLabel(s, i),
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      if (hasDevice || hasManual)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (hasDevice)
                              Icon(
                                warning
                                    ? Icons.warning_amber_rounded
                                    : cell?.clearance != null
                                    ? Icons.check
                                    : Icons.straighten,
                                size: 15,
                                color: ink,
                              ),
                            if (hasManual)
                              Icon(Icons.edit_outlined, size: 14, color: ink),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (!circular) {
      return LayoutBuilder(
        builder: (_, box) => GridView.count(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          crossAxisCount: math.max(1, (box.maxWidth / 64).floor()),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          mainAxisExtent: 50,
          children: [for (var i = 1; i <= count; i++) marker(i)],
        ),
      );
    }
    final side = count >= 11
        ? 250.0
        : count >= 9
        ? 222.0
        : 204.0;
    final radius = side / 2 - 25;
    final recorded = summary.cells.entries
        .where((e) => e.key.$1 == blade && e.value.measured)
        .length;
    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox.square(
          dimension: side,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: radius * 2,
                height: radius * 2,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: colors.outline, width: 1.5),
                ),
              ),
              SizedBox(
                width: side - 110,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'BLADE $blade',
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              letterSpacing: 1.2,
                              color: colors.onSurfaceVariant,
                            ),
                      ),
                      Text(
                        '$recorded / $count',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ],
                  ),
                ),
              ),
              for (var i = 1; i <= count; i++)
                Positioned(
                  left:
                      side / 2 +
                      radius * math.sin(2 * math.pi * (i - 1) / count) -
                      24,
                  top:
                      side / 2 -
                      radius * math.cos(2 * math.pi * (i - 1) / count) -
                      24,
                  width: 48,
                  height: 48,
                  child: marker(i),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
