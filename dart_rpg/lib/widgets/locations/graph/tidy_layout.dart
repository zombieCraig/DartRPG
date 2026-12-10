import 'dart:math' as math;
import 'dart:ui' show Offset;
import '../../../models/location.dart';
import 'location_graph_style.dart';

/// Works out a tidy arrangement for [locations], starting from [current]
/// positions (locations missing from it start near the middle).
///
/// A Fruchterman–Reingold force layout: every pair of nodes pushes apart,
/// connected nodes pull together, nodes of the same segment drift towards
/// each other, and a weak pull to the middle keeps unconnected nodes close.
/// Moves shrink each round (cooling) so the layout settles. Deterministic:
/// the same input always gives the same layout.
///
/// [spacing] is the preferred distance between nodes; big networks get
/// less so they fit. Returns new top-left positions for every location, centred on (0, 0) and
/// within [LocationGraphStyle.positionLimit].
Map<String, Offset> tidyLayout(
  List<Location> locations,
  Map<String, Offset> current, {
  double spacing = 250.0,
  int iterations = 300,
}) {
  final n = locations.length;
  if (n == 0) return {};

  final ids = [for (final l in locations) l.id];
  final index = {for (var i = 0; i < n; i++) ids[i]: i};
  final segments = [for (final l in locations) l.segment];

  // Start from where nodes are now. Nodes sharing a spot (or with none) are
  // fanned out on a small spiral so they can push apart.
  final pos = List<Offset>.generate(n, (i) {
    final p = current[ids[i]];
    final spiral = Offset(
      math.cos(i * 2.4) * (10.0 + i),
      math.sin(i * 2.4) * (10.0 + i),
    );
    return p == null ? spiral : p + spiral * 0.01;
  });

  final edges = <(int, int)>{};
  for (var i = 0; i < n; i++) {
    for (final targetId in locations[i].connectedLocationIds) {
      final j = index[targetId];
      if (j == null || j == i) continue;
      edges.add(i < j ? (i, j) : (j, i));
    }
  }

  // Ideal distance between nodes: [spacing], or less when that many nodes
  // at that spacing wouldn't fit on the canvas.
  final side = 2 * LocationGraphStyle.positionLimit;
  final k = math.min(spacing, 0.6 * math.sqrt(side * side / n));
  // Pull to the middle. The total push on a node grows with the node count,
  // so the pull does too; the floor keeps small maps compact.
  final gravity = math.max(0.6, 0.02 * n);
  const segmentPull = 0.08;
  var temperature = k;
  final cooling = temperature / iterations;

  final disp = List<Offset>.filled(n, Offset.zero);
  for (var round = 0; round < iterations; round++) {
    disp.fillRange(0, n, Offset.zero);

    // Every pair pushes apart: k² / d.
    for (var i = 0; i < n; i++) {
      for (var j = i + 1; j < n; j++) {
        var delta = pos[i] - pos[j];
        var d = delta.distance;
        if (d < 0.01) {
          delta = Offset(math.cos(i + j * 1.7), math.sin(i + j * 1.7));
          d = 1.0;
        }
        final push = delta / d * (k * k / d);
        disp[i] += push;
        disp[j] -= push;
      }
    }

    // Connections pull together: d² / k.
    for (final (i, j) in edges) {
      final delta = pos[i] - pos[j];
      final d = delta.distance;
      if (d < 0.01) continue;
      final pull = delta / d * (d * d / k);
      disp[i] -= pull;
      disp[j] += pull;
    }

    // Same-segment nodes gather; everything drifts gently to the middle.
    final centre = _mean(pos);
    final segmentCentres = <LocationSegment, Offset>{
      for (final s in segments.toSet())
        s: _mean([
          for (var i = 0; i < n; i++)
            if (segments[i] == s) pos[i]
        ]),
    };
    for (var i = 0; i < n; i++) {
      disp[i] += (centre - pos[i]) * gravity;
      disp[i] += (segmentCentres[segments[i]]! - pos[i]) * segmentPull;
    }

    // Move each node along its push, no further than the temperature.
    for (var i = 0; i < n; i++) {
      final d = disp[i].distance;
      if (d < 0.01) continue;
      pos[i] += disp[i] / d * math.min(d, temperature);
    }
    temperature = math.max(temperature - cooling, 1.0);
  }

  // Centre on (0, 0); shrink to fit the canvas if the layout is too wide.
  final centre = _mean(pos);
  var extent = 0.0;
  for (final p in pos) {
    final c = p - centre;
    extent = math.max(extent, math.max(c.dx.abs(), c.dy.abs()));
  }
  final limit = LocationGraphStyle.positionLimit;
  final shrink = extent > limit ? limit / extent : 1.0;

  return {
    for (var i = 0; i < n; i++)
      ids[i]: LocationGraphStyle.clampPosition((pos[i] - centre) * shrink),
  };
}

Offset _mean(List<Offset> points) {
  if (points.isEmpty) return Offset.zero;
  var sum = Offset.zero;
  for (final p in points) {
    sum += p;
  }
  return sum / points.length.toDouble();
}
