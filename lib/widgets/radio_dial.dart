import 'package:material_ui/material_ui.dart';

class RadioDial extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final Color activeColor;
  final double height;

  const RadioDial({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.activeColor = Colors.redAccent,
    this.height = 30,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          height: height,
          decoration: BoxDecoration(
            color: Colors.grey[900], // Slightly softer than black
            borderRadius: BorderRadius.circular(12), // <--- NEW: Matches your Cards
            border: Border.all(color: Colors.grey[700]!),
            boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size(double.infinity, height),
                painter: _RulerPainter(color: Colors.white24),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 0,
                  thumbShape: _NeedleThumbShape(color: activeColor, height: height),
                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 8),
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  tickMarkShape: SliderTickMarkShape.noTickMark,
                ),
                child: Slider(
                  value: value,
                  min: min,
                  max: max,
                  divisions: divisions,
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RulerPainter extends CustomPainter {
  final Color color;
  _RulerPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;

    const int tickCount = 20;
    final double step = size.width / tickCount;

    for (int i = 0; i <= tickCount; i++) {
      double x = i * step;
      double tickHeight = (i % 5 == 0) ? size.height * 0.5 : size.height * 0.2;
      canvas.drawLine(Offset(x, size.height), Offset(x, size.height - tickHeight), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _NeedleThumbShape extends SliderComponentShape {
  final Color color;
  final double height;
  const _NeedleThumbShape({required this.color, this.height = 30});

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size(2, height);

  @override
  void paint(PaintingContext context, Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final Canvas canvas = context.canvas;
    final Paint paint = Paint()..color = color..strokeWidth = 2;
    final double halfNeedle = (height / 2) - 1;

    canvas.drawLine(
      Offset(center.dx, center.dy - halfNeedle),
      Offset(center.dx, center.dy + halfNeedle),
      paint,
    );
  }
}