import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Groups sampled cover pixels into representative colors, weighted by area.
List<Color> extractPlayerPalette(Uint8List pixels) {
  final bins = <int, List<int>>{};
  for (var i = 0; i + 3 < pixels.length; i += 4) {
    if (pixels[i + 3] < 128) continue;
    final r = pixels[i], g = pixels[i + 1], b = pixels[i + 2];
    final key = (r ~/ 16 << 8) | (g ~/ 16 << 4) | (b ~/ 16);
    final bin = bins.putIfAbsent(key, () => [0, 0, 0, 0]);
    bin[0]++;
    bin[1] += r;
    bin[2] += g;
    bin[3] += b;
  }
  if (bins.isEmpty) return [];
  final points =
      bins.values
          .map(
            (bin) => _ColorPoint(
              bin[1] / bin[0],
              bin[2] / bin[0],
              bin[3] / bin[0],
              bin[0],
            ),
          )
          .toList()
        ..sort((a, b) => b.weight.compareTo(a.weight));
  final centers = <_ColorPoint>[points.first];
  while (centers.length < 5 && centers.length < points.length) {
    _ColorPoint? next;
    var best = 0.0;
    for (final point in points) {
      final distance = centers
          .map((center) => point.distanceTo(center))
          .reduce(math.min);
      final score = distance * math.sqrt(point.weight);
      if (score > best) {
        best = score;
        next = point;
      }
    }
    if (next == null || best == 0) break;
    centers.add(next);
  }
  var groups = <_ColorPoint>[];
  for (var iteration = 0; iteration < 10; iteration++) {
    final totals = List.generate(centers.length, (_) => [0.0, 0.0, 0.0, 0.0]);
    for (final point in points) {
      var closest = 0;
      var distance = point.distanceTo(centers.first);
      for (var i = 1; i < centers.length; i++) {
        final candidate = point.distanceTo(centers[i]);
        if (candidate < distance) {
          closest = i;
          distance = candidate;
        }
      }
      final total = totals[closest];
      total[0] += point.weight;
      total[1] += point.r * point.weight;
      total[2] += point.g * point.weight;
      total[3] += point.b * point.weight;
    }
    groups = [
      for (final total in totals)
        if (total[0] > 0)
          _ColorPoint(
            total[1] / total[0],
            total[2] / total[0],
            total[3] / total[0],
            total[0].round(),
          ),
    ];
    centers
      ..clear()
      ..addAll(groups);
  }
  groups.sort((a, b) => b.weight.compareTo(a.weight));
  final totalWeight = groups.fold<int>(0, (sum, group) => sum + group.weight);
  final chosen = <_ColorPoint>[];
  for (final group in groups) {
    if (chosen.isNotEmpty && group.weight < totalWeight * .04) continue;
    if (chosen.every((other) => group.distanceTo(other) >= 32 * 32)) {
      chosen.add(group);
    }
    if (chosen.length == 3) break;
  }
  return [
    for (final point in chosen)
      Color.fromARGB(255, point.r.round(), point.g.round(), point.b.round()),
  ];
}

class _ColorPoint {
  const _ColorPoint(this.r, this.g, this.b, this.weight);
  final double r, g, b;
  final int weight;
  double distanceTo(_ColorPoint other) =>
      math.pow(r - other.r, 2).toDouble() +
      math.pow(g - other.g, 2).toDouble() +
      math.pow(b - other.b, 2).toDouble();
}

/// Retains cover hues while limiting lightness for readable text.
List<Color> playerGradientColors(
  List<Color> palette, {
  required bool dark,
  required Color textColor,
}) {
  final colors = <Color>[];
  for (var i = 0; i < 3; i++) {
    final hsl = HSLColor.fromColor(palette[i % palette.length]);
    final lightness = dark ? [.24, .19, .15][i] : [.78, .84, .88][i];
    var color = hsl.withLightness(lightness).toColor();
    final target = dark ? Colors.black : Colors.white;
    while (_contrast(color, textColor) < 4.5) {
      color = Color.lerp(color, target, .08)!;
    }
    colors.add(color);
  }
  return colors;
}

/// Adjusts an accent toward the foreground until it is legible over the gradient.
Color playerReadableAccent(
  Color accent,
  List<Color> background,
  Color foreground,
) {
  var result = accent;
  final samples = <Color>[...background];
  for (var i = 0; i < background.length - 1; i++) {
    for (var step = 1; step < 10; step++) {
      samples.add(Color.lerp(background[i], background[i + 1], step / 10)!);
    }
  }
  while (samples.any((color) => _contrast(result, color) < 4.5)) {
    result = Color.lerp(result, foreground, .1)!;
    if (result == foreground) break;
  }
  return result;
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}
