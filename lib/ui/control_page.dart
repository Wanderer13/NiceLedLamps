import 'package:material_ui/material_ui.dart';

import '../ble/lamp_registry.dart';
import '../patterns/software_patterns.dart';
import '../protocol/lamp_models.dart';
import 'color_wheel.dart';

class ControlPage extends StatefulWidget {
  const ControlPage({super.key, required this.registry});

  final LampRegistry registry;

  @override
  State<ControlPage> createState() => _ControlPageState();
}

class _ControlPageState extends State<ControlPage> {
  @override
  void initState() {
    super.initState();
    widget.registry.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.registry.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Modes')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [ControlPanel(registry: widget.registry)],
      ),
    );
  }
}

class ControlPanel extends StatelessWidget {
  const ControlPanel({super.key, required this.registry});

  final LampRegistry registry;

  @override
  Widget build(BuildContext context) {
    final showWhite = registry.targets.any((lamp) => lamp.supportsWhite);
    final steady = registry.activePattern == null && registry.colorNeeded;
    final showColor = registry.connected.isNotEmpty && registry.colorNeeded;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                registry.activeLamp == null
                    ? 'Control'
                    : 'Control ${registry.activeLamp!.name}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const Text('Power'),
            Switch(
              value: registry.powerOn,
              onChanged: registry.targets.isEmpty ? null : registry.applyPower,
            ),
          ],
        ),
        if (registry.targets.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text('No garland is selected'),
          ),
        Text('Brightness ${registry.brightness}%'),
        Slider(
          value: registry.brightness.toDouble(),
          max: 100,
          onChanged: registry.targets.isEmpty
              ? null
              : (value) => registry.previewBrightness(value.round()),
          onChangeEnd: registry.targets.isEmpty
              ? null
              : (value) => registry.applyBrightness(value.round()),
        ),
        Text('Speed ${registry.speed}%'),
        Slider(
          value: registry.speed.toDouble(),
          max: 100,
          onChanged: registry.targets.isEmpty
              ? null
              : (value) => registry.previewSpeed(value.round()),
          onChangeEnd: registry.targets.isEmpty
              ? null
              : (value) => registry.applySpeed(value.round()),
        ),
        const SizedBox(height: 8),
        Text('Mode', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        _RhythmGroup(
          title: 'Solid',
          children: [
            FilterChip(
              label: const Text('Steady'),
              selected: steady,
              onSelected: registry.targets.isEmpty
                  ? null
                  : (_) => registry.applySolidColor(),
            ),
          ],
        ),
        for (final category in phoneRhythmCategories)
          _RhythmGroup(
            title: category.name,
            children: [
              for (final pattern in category.patterns)
                FilterChip(
                  label: Text(pattern.label),
                  selected: registry.activePattern == pattern,
                  onSelected: registry.targets.isEmpty
                      ? null
                      : (selected) {
                          if (selected) {
                            registry.startPattern(pattern);
                          } else {
                            registry.stopPattern();
                          }
                        },
                ),
            ],
          ),
        if (registry.activePattern == SoftwarePattern.pace) ...[
          Text(
            registry.paceLineHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
        if (registry.activePattern == SoftwarePattern.tree) ...[
          Text(
            'Tree twinkles green, red, gold, and warm white. Speed sets how fast the lights blink.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
        if (registry.activePattern == SoftwarePattern.snow) ...[
          Text(
            'Snow sparkles white and ice blue. Speed sets the sparkle rate.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
        if (registry.activePattern == SoftwarePattern.holly) ...[
          Text(
            'Holly runs red and green along the strip. Speed sets how fast the colors move.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
        if (showColor) ...[
          const SizedBox(height: 8),
          Text(
            registry.activePattern == SoftwarePattern.pace ? 'Pace colors' : 'Color',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (registry.activePattern == SoftwarePattern.pace) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < registry.paceColors.length; i++)
                  ChoiceChip(
                    label: Text('Color ${i + 1}'),
                    selected: registry.paceSlot == i,
                    avatar: CircleAvatar(
                      backgroundColor: Color.fromARGB(
                        255,
                        registry.paceColors[i].r,
                        registry.paceColors[i].g,
                        registry.paceColors[i].b,
                      ),
                    ),
                    onSelected: registry.targets.isEmpty
                        ? null
                        : (_) => registry.selectPaceSlot(i),
                  ),
                ActionChip(
                  label: const Text('Add color'),
                  onPressed: registry.targets.isEmpty ||
                          registry.paceColors.length >=
                              SoftwarePatternEngine.maxPaceColors
                      ? null
                      : () => registry.addPaceColor(),
                ),
                if (registry.paceColors.length >
                    SoftwarePatternEngine.minPaceColors)
                  ActionChip(
                    label: const Text('Remove color'),
                    onPressed: registry.targets.isEmpty
                        ? null
                        : () => registry.removePaceColor(),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in _presets)
                ChoiceChip(
                  label: Text(preset.name),
                  selected: registry.color.hex == preset.color.hex,
                  avatar: CircleAvatar(
                    backgroundColor: Color.fromARGB(
                      255,
                      preset.color.r,
                      preset.color.g,
                      preset.color.b,
                    ),
                  ),
                  onSelected: registry.targets.isEmpty
                      ? null
                      : (_) => registry.applyColor(preset.color),
                ),
            ],
          ),
          const SizedBox(height: 12),
          ColorWheel(
            color: registry.color,
            onChanged: (color) => registry.applyColor(color, immediate: false),
            onChangeEnd: (color) => registry.applyColor(color),
          ),
        ],
        if (showWhite) ...[
          const SizedBox(height: 8),
          Text('White ${registry.white}'),
          Slider(
            value: registry.white.toDouble(),
            max: 255,
            onChanged: registry.targets.isEmpty
                ? null
                : (value) => registry.applyWhite(value.round()),
          ),
        ],
        if (registry.lastError != null) ...[
          const SizedBox(height: 12),
          Text(
            registry.lastError!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
      ],
    );
  }
}

class _RhythmGroup extends StatelessWidget {
  const _RhythmGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: children,
          ),
        ],
      ),
    );
  }
}

class _Preset {
  const _Preset(this.name, this.color);

  final String name;
  final RgbColor color;
}

const List<_Preset> _presets = [
  _Preset('Red', RgbColor(255, 0, 0)),
  _Preset('Orange', RgbColor(255, 120, 0)),
  _Preset('Yellow', RgbColor(255, 220, 0)),
  _Preset('Green', RgbColor(0, 200, 40)),
  _Preset('Cyan', RgbColor(0, 180, 255)),
  _Preset('Blue', RgbColor(40, 60, 255)),
  _Preset('Purple', RgbColor(180, 0, 255)),
  _Preset('Pink', RgbColor(255, 80, 160)),
  _Preset('Warm', RgbColor(255, 170, 90)),
  _Preset('White', RgbColor(255, 255, 255)),
];
