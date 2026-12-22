import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../protocol/lamp_models.dart';

class ColorWheel extends StatefulWidget {
  const ColorWheel({
    super.key,
    required this.color,
    required this.onChanged,
    this.onChangeEnd,
  });

  final RgbColor color;
  final ValueChanged<RgbColor> onChanged;
  final ValueChanged<RgbColor>? onChangeEnd;

  @override
  State<ColorWheel> createState() => _ColorWheelState();
}

class _ColorWheelState extends State<ColorWheel> {
  late RgbColor _current = widget.color;

  @override
  void didUpdateWidget(covariant ColorWheel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _current = widget.color;
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = min(constraints.maxWidth, constraints.maxHeight);
          return GestureDetector(
            onPanDown: (details) => _emit(details.localPosition, size),
            onPanUpdate: (details) => _emit(details.localPosition, size),
            onPanEnd: (_) => widget.onChangeEnd?.call(_current),
            onTapUp: (details) {
              final next = _colorAt(details.localPosition, size);
              if (next == null) return;
              _emitColor(next);
              widget.onChangeEnd?.call(next);
            },
            child: CustomPaint(
              painter: _WheelPainter(widget.color),
              size: Size.square(size),
            ),
          );
        },
      ),
    );
  }

  void _emit(Offset position, double size) {
    final next = _colorAt(position, size);
    if (next != null) _emitColor(next);
  }

  void _emitColor(RgbColor next) {
    _current = next;
    widget.onChanged(next);
  }

  RgbColor? _colorAt(Offset position, double size) {
    final center = Offset(size / 2, size / 2);
    final delta = position - center;
    final radius = size / 2;
    final distance = delta.distance;
    if (distance > radius) return null;
    final hue = (atan2(delta.dy, delta.dx) * 180 / pi + 360) % 360;
    final saturation = (distance / radius).clamp(0.0, 1.0);
    return _hsv(hue, saturation, 1);
  }

  static RgbColor _hsv(double hue, double saturation, double value) {
    final c = value * saturation;
    final x = c * (1 - (((hue / 60) % 2) - 1).abs());
    final m = value - c;
    late double r;
    late double g;
    late double b;
    if (hue < 60) {
      r = c;
      g = x;
      b = 0;
    } else if (hue < 120) {
      r = x;
      g = c;
      b = 0;
    } else if (hue < 180) {
      r = 0;
      g = c;
      b = x;
    } else if (hue < 240) {
      r = 0;
      g = x;
      b = c;
    } else if (hue < 300) {
      r = x;
      g = 0;
      b = c;
    } else {
      r = c;
      g = 0;
      b = x;
    }
    return RgbColor(
      ((r + m) * 255).round().clamp(0, 255),
      ((g + m) * 255).round().clamp(0, 255),
      ((b + m) * 255).round().clamp(0, 255),
    );
  }
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.color);

  final RgbColor color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    const steps = 72;
    for (var i = 0; i < steps; i++) {
      final start = (i / steps) * 2 * pi;
      final sweep = (2 * pi) / steps + 0.01;
      final paint = Paint()
        ..shader = SweepGradient(
          colors: [
            HSVColor.fromAHSV(1, (i / steps) * 360, 1, 1).toColor(),
            HSVColor.fromAHSV(1, ((i + 1) / steps) * 360, 1, 1).toColor(),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        sweep,
        true,
        paint,
      );
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white, Colors.white.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawCircle(
      center,
      radius * 0.28,
      Paint()..color = Color.fromARGB(255, color.r, color.g, color.b),
    );
    canvas.drawCircle(
      center,
      radius * 0.28,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _WheelPainter oldDelegate) {
    return oldDelegate.color.r != color.r ||
        oldDelegate.color.g != color.g ||
        oldDelegate.color.b != color.b;
  }
}
