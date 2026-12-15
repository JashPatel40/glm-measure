import 'dart:convert';
import 'package:flutter/material.dart';

typedef Setup = Map<String, dynamic>;
String inspectionId(Setup s) => s['id'] as String? ?? 'legacy-${s['created']}';
String inspectionIdentity(Setup s) => [
  s['project'],
  s['machine'],
].whereType<String>().where((v) => v.trim().isNotEmpty).join(' · ');
Setup configurationOf(Setup source) =>
    jsonDecode(
          jsonEncode({
            for (final key in [
              'blades',
              'positions',
              'project',
              'machine',
              'labels',
              'angles',
              'offsetMm',
              'unit',
              'offsetUnit',
            ])
              if (source[key] != null) key: source[key],
          }),
        )
        as Setup;

final builtInSetups = <Setup>[
  {
    'name': 'Standard ANFD',
    'blades': 2,
    'positions': 8,
    'angles': {for (var i = 1; i <= 8; i++) '$i': (i - 1) * 45},
  },
  {
    'name': 'Quarter-turn survey',
    'blades': 2,
    'positions': 4,
    'angles': {'1': 0, '2': 90, '3': 180, '4': 270},
  },
];

String degreeLabel(num a) => '${a == a.truncate() ? a.toInt() : a}°';
String diagramLabel(Setup s, int p) {
  final angle = s['angles']?['$p'] as num?;
  return angle != null
      ? degreeLabel(angle)
      : (s['labels']?['$p'] as String? ?? '$p');
}

String setupPositionName(Setup s, int p) {
  final label = s['labels']?['$p'] as String? ?? 'Position $p';
  final angle = s['angles']?['$p'] as num?;
  return angle == null ? label : '$label · ${degreeLabel(angle)}';
}

Future<Setup?> positionEditor(BuildContext context, Setup s, int p) async {
  final key = GlobalKey<FormState>();
  String name = s['labels']?['$p'] ?? '',
      angle = s['angles']?['$p']?.toString() ?? '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Edit position $p'),
      scrollable: true,
      content: Form(
        key: key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: name,
              decoration: InputDecoration(
                labelText: 'Position name',
                hintText: 'Position $p',
              ),
              maxLength: 80,
              textInputAction: TextInputAction.next,
              onSaved: (v) => name = v!.trim(),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: angle,
              decoration: const InputDecoration(
                labelText: 'Angle (optional)',
                suffixText: '°',
                helperText: '0° to less than 360°',
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final a = double.tryParse(v.trim());
                return a == null || !a.isFinite || a < 0 || a >= 360
                    ? 'Enter an angle from 0 to below 360'
                    : null;
              },
              onSaved: (v) => angle = v!.trim(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (key.currentState!.validate()) {
              key.currentState!.save();
              Navigator.pop(ctx, true);
            }
          },
          child: const Text('Save position'),
        ),
      ],
    ),
  );
  if (ok != true) return null;
  final labels = <String, dynamic>{...?s['labels'] as Map<String, dynamic>?};
  final angles = <String, dynamic>{...?s['angles'] as Map<String, dynamic>?};
  if (name.isEmpty) {
    labels.remove('$p');
  } else {
    labels['$p'] = name;
  }
  if (angle.isEmpty) {
    angles.remove('$p');
  } else {
    angles['$p'] = double.parse(angle);
  }
  return {'labels': labels, 'angles': angles};
}

class SetupChooser extends StatelessWidget {
  const SetupChooser({
    super.key,
    required this.templates,
    required this.sessions,
  });
  final List<Setup> templates, sessions;
  @override
  Widget build(BuildContext context) {
    Widget group(String title, List<Setup> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
          child: Text(title, style: Theme.of(context).textTheme.titleSmall),
        ),
        for (final s in rows)
          ListTile(
            title: Text(s['name']),
            subtitle: Text(
              [
                if (sessions.contains(s) &&
                    s['project']?.toString().isNotEmpty == true)
                  s['project'],
                '${s['blades']} blades · ${s['positions']} positions',
              ].join(' / '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pop(context, s),
          ),
      ],
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Choose a setup')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (templates.isNotEmpty) group('My templates', templates),
            group('Built-in templates', builtInSetups),
            ListTile(
              leading: const Icon(Icons.add),
              title: const Text('Create a template'),
              onTap: () => Navigator.pop(context, <String, dynamic>{
                'newTemplate': true,
              }),
            ),
            if (sessions.isNotEmpty)
              group('Copy an inspection setup', sessions),
          ],
        ),
      ),
    );
  }
}

class TemplateEditor extends StatefulWidget {
  const TemplateEditor({super.key, required this.source});
  final Setup source;
  @override
  State<TemplateEditor> createState() => _TemplateState();
}

class _TemplateState extends State<TemplateEditor> {
  final form = GlobalKey<FormState>();
  late final Setup config;
  String name = '';
  @override
  void initState() {
    super.initState();
    config = configurationOf(widget.source);
  }

  void submit() {
    if (!form.currentState!.validate()) return;
    form.currentState!.save();
    for (final key in ['labels', 'angles']) {
      (config[key] as Map?)?.removeWhere(
        (k, v) => int.parse(k) > config['positions'],
      );
    }
    Navigator.pop(context, {...config, 'name': name});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Create template'),
      actions: [
        TextButton(onPressed: submit, child: const Text('Save template')),
      ],
    ),
    body: SafeArea(
      child: Form(
        key: form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                decoration: const InputDecoration(labelText: 'Template name'),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Enter a name' : null,
                onSaved: (v) => name = v!.trim(),
              ),
              for (final key in ['machine', 'blades', 'positions', 'offsetMm'])
                Padding(
                  padding: const EdgeInsets.only(top: 18),
                  child: TextFormField(
                    initialValue: config[key]?.toString() ?? '',
                    keyboardType: key == 'machine'
                        ? TextInputType.text
                        : const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: {
                        'machine': 'Machine (optional)',
                        'blades': 'Blades',
                        'positions': 'Positions',
                        'offsetMm': 'Default offset (mm)',
                      }[key],
                      helperText: key == 'offsetMm'
                          ? 'Leave blank for raw distance.'
                          : null,
                    ),
                    validator: (v) {
                      if (key == 'machine') return null;
                      if (key == 'offsetMm') {
                        if (v!.trim().isEmpty) return null;
                        final d = double.tryParse(v.trim());
                        return d != null && d.isFinite && d >= 0
                            ? null
                            : 'Enter a non-negative offset';
                      }
                      final n = int.tryParse(v ?? '');
                      return n != null && n >= 1 && n <= 64
                          ? null
                          : 'Enter 1 to 64';
                    },
                    onChanged: (v) {
                      if (key == 'positions') {
                        final n = int.tryParse(v);
                        if (n != null && n > 0 && n <= 64)
                          setState(() => config[key] = n);
                      }
                    },
                    onSaved: (v) => config[key] = key == 'machine'
                        ? v!.trim()
                        : key == 'offsetMm'
                        ? double.tryParse(v!.trim())
                        : int.parse(v!),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                'Position labels and angles',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (int p = 1; p <= config['positions']; p++)
                ListTile(
                  title: Text(setupPositionName(config, p)),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () async {
                    final v = await positionEditor(context, config, p);
                    if (v != null && mounted) setState(() => config.addAll(v));
                  },
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
