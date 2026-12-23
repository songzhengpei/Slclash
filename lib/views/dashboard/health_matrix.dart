part of 'dashboard_modules_rows.dart';

class _HealthDotMatrixPainter extends CustomPainter {
  _HealthDotMatrixPainter(this.parts, {required this.emptyColor});

  static const int columns = 12;
  static const int rows = 3;
  static const int totalDots = columns * rows;
  static const Size matrixSize = Size(132, 30);

  final List<(int, Color)> parts;
  final Color emptyColor;

  List<Color> _allocateDots() {
    final active = parts.where((p) => p.$1 > 0).toList();
    final total = active.fold<int>(0, (sum, p) => sum + p.$1);
    if (total <= 0) {
      return List<Color>.filled(totalDots, emptyColor);
    }
    final exact = [for (final p in active) p.$1 * totalDots / total];
    final counts = [for (final q in exact) math.max(1, q.floor())];
    final remainders = [
      for (var i = 0; i < active.length; i++) exact[i] - exact[i].floor(),
    ];

    var assigned = counts.fold<int>(0, (a, b) => a + b);
    while (assigned < totalDots) {
      var best = 0;
      for (var i = 1; i < active.length; i++) {
        if (remainders[i] > remainders[best] ||
            (remainders[i] == remainders[best] &&
                active[i].$1 > active[best].$1)) {
          best = i;
        }
      }
      counts[best] += 1;
      remainders[best] = -1;
      assigned += 1;
    }
    while (assigned > totalDots) {
      var largest = -1;
      for (var i = 0; i < active.length; i++) {
        if (counts[i] > 1 && (largest == -1 || counts[i] > counts[largest])) {
          largest = i;
        }
      }
      if (largest == -1) break;
      counts[largest] -= 1;
      assigned -= 1;
    }

    final dots = <Color>[];
    for (var i = 0; i < active.length; i++) {
      for (var k = 0; k < counts[i] && dots.length < totalDots; k++) {
        dots.add(active[i].$2);
      }
    }
    while (dots.length < totalDots) {
      dots.add(emptyColor);
    }
    return dots;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final dots = _allocateDots();
    final paint = Paint()..isAntiAlias = true;
    // Fill by column so the distribution reads left to right like the
    // adjacent quota bar. The numbers remain exact even for tiny groups.
    final dotRadius = math.min(
      2.8,
      math.min(size.width / columns, size.height / rows) * .32,
    );
    final dx = (size.width - dotRadius * 2) / (columns - 1);
    final dy = (size.height - dotRadius * 2) / (rows - 1);
    for (var i = 0; i < totalDots; i++) {
      final col = i ~/ rows;
      final row = i % rows;
      paint.color = dots[i];
      canvas.drawCircle(
        Offset(dotRadius + col * dx, dotRadius + row * dy),
        dotRadius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_HealthDotMatrixPainter old) {
    if (old.emptyColor != emptyColor || old.parts.length != parts.length) {
      return true;
    }
    for (var i = 0; i < parts.length; i++) {
      if (old.parts[i] != parts[i]) return true;
    }
    return false;
  }
}
