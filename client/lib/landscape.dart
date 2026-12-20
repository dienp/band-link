import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A continuous ridgeline in the band illustration and sample dial.
class Landscape extends CustomPainter {
  final bool dial;
  const Landscape({this.dial = false});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final area = Offset.zero & size;
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: dial
            ? const [
                Color(0xff072b37),
                Color(0xff0b5760),
                Color(0xfff4a974),
                Color(0xffffdf9f),
              ]
            : const [
                Color(0xffb8e1dd),
                Color(0xffd5efe4),
                Color(0xffffebc2),
                Color(0xfffff3dd),
              ],
        stops: dial ? const [0, .49, .72, 1] : const [0, .38, .67, 1],
      ).createShader(area);
    canvas.drawRect(area, paint);
    final sun = Offset(w * (dial ? 0.66 : .72), h * (dial ? 0.674 : .405));
    final radius = math.min(w, h) * (dial ? 0.165 : .126);
    paint.shader = RadialGradient(
      colors: [const Color(0x88ffdf91), const Color(0x00ffd488)],
    ).createShader(Rect.fromCircle(center: sun, radius: radius * 2.8));
    canvas.drawCircle(sun, radius * 2.8, paint);
    paint.shader = null;
    paint.color = dial ? const Color(0xffffd77b) : const Color(0xffffcc77);
    canvas.drawCircle(sun, radius, paint);
    if (!dial) {
      for (final bird in [
        (0.27, 0.34, 1.0),
        (0.22, 0.30, .7),
        (.32, .27, .55),
        (.84, .22, .58),
      ]) {
        final x = w * bird.$1,
            y = h * bird.$2,
            s = bird.$3 * math.min(w, h) * .032;
        canvas.drawPath(
          Path()
            ..moveTo(x - s, y - s * .26)
            ..quadraticBezierTo(x - s * .35, y - s * .29, x, y + s * .19)
            ..quadraticBezierTo(x + s * .28, y - s * .42, x + s, y - s * .54),
          Paint()
            ..color = const Color(0xff457c78)
            ..strokeWidth = 1.6
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke,
        );
      }
    }
    final colors = dial
        ? const [0xffcc8164, 0xff8a615e, 0xff455157, 0xff193d41, 0xff092b30]
        : const [0xffa1c6b4, 0xff79b3aa, 0xff4c9993, 0xff237976, 0xff0a5254];
    // Fixed control points, softened by three scales of terrain detail.
    const heights = [
      [.53, .46, .58, .51, .39, .5, .45, .52, .46, .36],
      [.57, .62, .56, .63, .57, .65, .59, .54, .6, .52],
      [.72, .64, .7, .69, .77, .71, .69, .61, .67, .59],
      [.74, .76, .81, .78, .85, .83, .76, .82, .74, .66],
      [.86, .81, .87, .91, .93, .95, .92, .86, .81, .76],
    ];
    for (int layer = 0; layer < 5; layer++) {
      final rand = math.Random(99 + layer);
      double level(double x) {
        final u = (x / w).clamp(0.0, .99999) * 9;
        final i = u.floor();
        final a = heights[layer];
        final v = a[i] + (a[i + 1] - a[i]) * (u - i);
        final b =
            math.sin(x * 21 / w + layer) * .012 +
            math.sin(x * 91 / w + layer) * .005 +
            math.sin(x * 231 / w + layer) * .002;
        return h * (dial ? 0.462 + (v + b) * .55 : v + b);
      }

      final ridge = Path()..moveTo(0, h);
      for (double x = 0; x < w; x += 1.4) {
        ridge.lineTo(x, level(x) + rand.nextDouble() * h * .006);
      }
      ridge
        ..lineTo(w, level(w))
        ..lineTo(w, h)
        ..close();
      final color = Color(colors[layer]);
      paint.shader =
          LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color,
              Color.lerp(
                color,
                dial ? const Color(0xff13192b) : const Color(0xffe9f6e7),
                layer == 4 ? 0.06 : .41,
              )!,
            ],
          ).createShader(
            Rect.fromLTRB(
              0,
              h * (dial ? 0.64 + layer * .055 : .44 + layer * .1),
              w,
              h,
            ),
          );
      canvas.drawPath(ridge, paint);
      paint.shader = null;
      paint.color = color;
      if (layer >= 3) {
        final trees = Path();
        for (double x = 0; x < w;) {
          final y = level(x) + h * .015;
          final s =
              h *
              (layer == 3 ? 0.065 : .16) *
              (.18 + rand.nextDouble() * .85) *
              (dial ? 0.55 : 1);
          for (int j = 0; j < 4; j++) {
            final t = y - s + j * s * .167;
            final width = s * (.055 + j * .024);
            trees
              ..moveTo(x, t)
              ..lineTo(x - width, t + s * .48)
              ..lineTo(x + width, t + s * .48)
              ..close();
          }
          x += math.max(1.1, s * .105);
        }
        canvas.drawPath(trees, paint);
      }
    }
  }

  @override
  bool shouldRepaint(Landscape oldDelegate) => dial != oldDelegate.dial;
}
