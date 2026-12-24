import 'package:material_ui/material_ui.dart';

import '../patterns/lamp_modes.dart';
import '../patterns/mode_settings.dart';
import '../patterns/software_patterns.dart';
import '../protocol/lamp_models.dart';
import 'color_wheel.dart';

/// A titled row of chips.
class ChipGroup extends StatelessWidget {
  const ChipGroup({super.key, required this.title, required this.children});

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
          Wrap(spacing: 8, runSpacing: 8, children: children),
        ],
      ),
    );
  }
}

/// The settings that only some modes have on some lamps.
class ModeOptionControls extends StatelessWidget {
  const ModeOptionControls({
    super.key,
    required this.options,
    required this.pattern,
    required this.settings,
    required this.onReverse,
    required this.onStyle,
    required this.onStep,
    required this.onDensity,
  });

  final Set<ModeOption> options;
  final SoftwarePattern pattern;
  final ModeSettings settings;
  final ValueChanged<bool> onReverse;
  final ValueChanged<int> onStyle;
  final ValueChanged<PaletteStep> onStep;

  /// `immediate` is false while the slider moves.
  final void Function(int density, {bool immediate}) onDensity;

  @override
  Widget build(BuildContext context) {
    final density = settings.density ?? 100;
    final styles = segmentStylesFor(pattern);
    final style =
        settings.style ?? segmentEffectFor(pattern, const [RgbColor(0, 0, 0)]).otherMode;
    final step = settings.step ?? paletteEffectFor(pattern, const [], custom: true)!.step;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (options.contains(ModeOption.direction))
          DirectionChips(reverse: settings.reverse ?? false, onChanged: onReverse),
        if (options.contains(ModeOption.style))
          ChipGroup(
            title: 'Style',
            children: [
              for (final (i, value) in styles.indexed)
                ChoiceChip(
                  label: Text('Style ${i + 1}'),
                  selected: style == value,
                  onSelected: (_) => onStyle(value),
                ),
            ],
          ),
        if (options.contains(ModeOption.step))
          ChipGroup(
            title: 'Color change',
            children: [
              for (final value in PaletteStep.values)
                ChoiceChip(
                  label: Text(switch (value) {
                    PaletteStep.gradual => 'Smooth',
                    PaletteStep.jump => 'Jump',
                    PaletteStep.strobe => 'Flash',
                  }),
                  selected: step == value,
                  onSelected: (_) => onStep(value),
                ),
            ],
          ),
        if (options.contains(ModeOption.density)) ...[
          Text('Density $density%'),
          Slider(
            value: density.toDouble(),
            min: 1,
            max: 100,
            onChanged: (value) => onDensity(value.round(), immediate: false),
            onChangeEnd: (value) => onDensity(value.round(), immediate: true),
          ),
        ],
      ],
    );
  }
}

class DirectionChips extends StatelessWidget {
  const DirectionChips({super.key, required this.reverse, required this.onChanged});

  final bool reverse;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return ChipGroup(
      title: 'Direction',
      children: [
        for (final value in const [false, true])
          ChoiceChip(
            label: Text(value ? 'Reverse' : 'Forward'),
            selected: reverse == value,
            onSelected: (_) => onChanged(value),
          ),
      ],
    );
  }
}

/// One chip for each color of a palette, with buttons to add and remove.
class PaletteChips extends StatelessWidget {
  const PaletteChips({
    super.key,
    required this.colors,
    required this.slot,
    required this.minColors,
    required this.maxColors,
    required this.onSelect,
    required this.onAdd,
    required this.onRemove,
    this.extra,
  });

  final List<RgbColor> colors;
  final int slot;
  final int minColors;
  final int maxColors;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (i, color) in colors.indexed)
          ChoiceChip(
            label: Text('Color ${i + 1}'),
            selected: slot == i,
            avatar: CircleAvatar(backgroundColor: flutterColor(color)),
            onSelected: (_) => onSelect(i),
          ),
        ?extra,
        ActionChip(
          label: const Text('Add color'),
          onPressed: colors.length >= maxColors ? null : onAdd,
        ),
        if (colors.length > minColors)
          ActionChip(label: const Text('Remove color'), onPressed: onRemove),
      ],
    );
  }
}

/// Ready colors and the color wheel. `immediate` is false during a drag.
class ColorPicker extends StatelessWidget {
  const ColorPicker({
    super.key,
    required this.color,
    required this.onChanged,
    this.enabled = true,
  });

  final RgbColor color;
  final bool enabled;
  final void Function(RgbColor color, {bool immediate}) onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (name, preset) in _presets)
              ChoiceChip(
                label: Text(name),
                selected: color.hex == preset.hex,
                avatar: CircleAvatar(backgroundColor: flutterColor(preset)),
                onSelected: enabled ? (_) => onChanged(preset, immediate: true) : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
        ColorWheel(
          color: color,
          onChanged: (next) => onChanged(next, immediate: false),
          onChangeEnd: (next) => onChanged(next, immediate: true),
        ),
      ],
    );
  }
}

Color flutterColor(RgbColor color) => Color.fromARGB(255, color.r, color.g, color.b);

const List<(String, RgbColor)> _presets = [
  ('Red', RgbColor(255, 0, 0)),
  ('Orange', RgbColor(255, 120, 0)),
  ('Yellow', RgbColor(255, 220, 0)),
  ('Green', RgbColor(0, 200, 40)),
  ('Cyan', RgbColor(0, 180, 255)),
  ('Blue', RgbColor(40, 60, 255)),
  ('Purple', RgbColor(180, 0, 255)),
  ('Pink', RgbColor(255, 80, 160)),
  ('Warm', RgbColor(255, 170, 90)),
  ('White', RgbColor(255, 255, 255)),
];
