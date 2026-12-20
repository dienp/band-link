import 'language.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package.dart';
import 'landscape.dart';

const forest = Color(0xff006859),
    ink = Color(0xff102e30),
    muted = Color(0xff4b6364),
    mint = Color(0xffe4f4ee);

class Preview extends StatefulWidget {
  final Package? package;
  const Preview(this.package, {super.key});
  @override
  State<Preview> createState() => _PreviewState();
}

class _PreviewState extends State<Preview> {
  ui.Image? face;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    updateArt();
    timer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (widget.package == null) setState(() {});
    });
  }

  @override
  void didUpdateWidget(Preview old) {
    super.didUpdateWidget(old);
    if (old.package != widget.package) updateArt();
  }

  void updateArt() {
    face?.dispose();
    face = null;
    final p = widget.package;
    if (p != null && !p.app) {
      ui.decodeImageFromPixels(p.preview!, 212, 520, ui.PixelFormat.rgba8888, (
        img,
      ) {
        if (!mounted || widget.package != p) {
          img.dispose();
          return;
        }
        setState(() => face = img);
      });
    }
  }

  @override
  void dispose() {
    timer.cancel();
    face?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.package;
    final now = DateTime.now();
    final days = context.vi
        ? ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN']
        : ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'];
    final still = MediaQuery.disableAnimationsOf(context);
    final watch = SizedBox(
      width: 350,
      height: 750,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Positioned.fill(child: CustomPaint(painter: _Casing())),
          ClipRRect(
            borderRadius: BorderRadius.circular(106),
            child: SizedBox(
              width: 212,
              height: 520,
              child: ColoredBox(
                color: Colors.black,
                child: p == null
                    ? CustomPaint(
                        painter: const Landscape(dial: true),
                        child: Column(
                          children: [
                            const SizedBox(height: 63),
                            Text(
                              '${days[now.weekday - 1]}  ${now.day}',
                              textScaler: TextScaler.noScaling,
                              style: const TextStyle(
                                color: Color(0xffb6efdc),
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.3,
                              ),
                            ),
                            const SizedBox(height: 6),
                            for (final v in [now.hour, now.minute])
                              SizedBox(
                                height: 104,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    v.toString().padLeft(2, '0'),
                                    maxLines: 1,
                                    textScaler: TextScaler.noScaling,
                                    style: TextStyle(
                                      fontSize: 126,
                                      height: .88,
                                      letterSpacing: -4,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                      shadows: [
                                        Shadow(
                                          color: Colors.black.withValues(
                                            alpha: .15,
                                          ),
                                          blurRadius: 5,
                                          offset: const Offset(1, 3),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            const Spacer(),
                            const Icon(
                              Icons.directions_walk_rounded,
                              size: 42,
                              color: Color(0xffaceccf),
                            ),
                            const SizedBox(height: 33),
                          ],
                        ),
                      )
                    : p.app
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (p.preview != null)
                            Image.memory(
                              p.preview!,
                              width: 112,
                              height: 112,
                              errorBuilder: (_, _, _) => const Icon(
                                Icons.apps,
                                color: Colors.white,
                                size: 68,
                              ),
                            )
                          else
                            const Icon(
                              Icons.apps,
                              color: Colors.white,
                              size: 68,
                            ),
                          const SizedBox(height: 20),
                          Text(
                            p.name,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      )
                    : RawImage(image: face, fit: BoxFit.fill),
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      image: true,
      label: p == null
          ? context.vi
                ? 'Minh họa vòng với mặt đồng hồ mẫu'
                : 'Band with a sample clock'
          : context.vi
          ? 'Xem trước ${p.name}'
          : 'Preview of ${p.name}',
      child: ExcludeSemantics(
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              const RepaintBoundary(child: CustomPaint(painter: Landscape())),
              Align(
                alignment: Alignment.center,
                child: FractionallySizedBox(
                  heightFactor: p == null ? 1.14 : 1.19,
                  child: AnimatedRotation(
                    turns: p == null ? 0.038 : 0,
                    duration: still
                        ? Duration.zero
                        : const Duration(milliseconds: 360),
                    curve: Curves.easeOutCubic,
                    child: FittedBox(child: watch),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Casing extends CustomPainter {
  const _Casing();
  @override
  void paint(Canvas c, Size size) {
    final paint = Paint();
    // Render the graphite case, edge bevels and band as one piece at dial scale.
    final strap = Rect.fromLTRB(71, -90, 279, 840);
    paint.shader = const LinearGradient(
      colors: [
        Color(0xff101a1e),
        Color(0xff374146),
        Color(0xff485257),
        Color(0xff30383e),
        Color(0xff141e22),
        Color(0xff091216),
      ],
      stops: [0, .025, .18, .68, .96, 1],
    ).createShader(strap);
    c.drawRect(strap, paint);
    paint.shader = null;
    for (int j = 0; j < 5; j++) {
      final o = Offset(175, 686.0 + 38 * j);
      final hole = RRect.fromRectAndRadius(
        Rect.fromCenter(center: o, width: 31, height: 18),
        const Radius.circular(10),
      );
      c.drawRRect(
        hole.shift(const Offset(0, 2)),
        paint..color = const Color(0xff586267),
      );
      c.drawRRect(hole, paint..color = const Color(0xff0d1517));
    }
    RRect frame(double inset) => RRect.fromRectAndRadius(
      Rect.fromLTRB(42 + inset, 86 + inset, 308 - inset, 664 - inset),
      const Radius.circular(140),
    );
    c.drawShadow(
      Path()..addRRect(frame(0)),
      const Color(0xaa0b242a),
      20,
      false,
    );
    void bevel(double inset, List<int> shades) {
      final r = frame(inset);
      paint.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: shades.map((v) => Color(v)).toList(),
      ).createShader(r.outerRect);
      c.drawRRect(r, paint);
      paint.shader = null;
    }

    bevel(0, [
      0xff333d42,
      0xff9da7ad,
      0xff47515a,
      0xff091118,
      0xff667078,
      0xff11171e,
    ]);
    bevel(3, [
      0xffc7d1d4,
      0xff697580,
      0xffbbc2c9,
      0xff1e252a,
      0xff535f65,
      0xff141c20,
    ]);
    bevel(8, [0xff555f68, 0xff141d21, 0xff30373b, 0xff050808, 0xff878e94]);
    bevel(11, [0xff222d32, 0xff04090e, 0xff050709, 0xff151c1e]);
    c.drawRRect(frame(16), paint..color = const Color(0xff030708));
  }

  @override
  bool shouldRepaint(_Casing oldDelegate) => false;
}
