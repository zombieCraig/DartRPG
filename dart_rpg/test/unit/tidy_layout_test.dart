import 'dart:math' as math;

import 'package:dart_rpg/models/location.dart';
import 'package:dart_rpg/widgets/locations/graph/location_graph_style.dart';
import 'package:dart_rpg/widgets/locations/graph/tidy_layout.dart';
import 'package:flutter_test/flutter_test.dart';

/// [count] locations in a row [gap] apart, each connected to the next.
List<Location> _chain(int count, double gap) {
  final locations = List.generate(
      count, (i) => Location(name: 'L$i')..updatePosition(i * gap, 0));
  for (var i = 0; i < count - 1; i++) {
    locations[i].addConnection(locations[i + 1].id);
    locations[i + 1].addConnection(locations[i].id);
  }
  return locations;
}

Map<String, Offset> _positions(List<Location> locations) =>
    {for (final l in locations) l.id: Offset(l.x ?? 0, l.y ?? 0)};

double _minDistance(Map<String, Offset> layout) {
  final points = layout.values.toList();
  var best = double.infinity;
  for (var i = 0; i < points.length; i++) {
    for (var j = i + 1; j < points.length; j++) {
      best = math.min(best, (points[i] - points[j]).distance);
    }
  }
  return best;
}

void main() {
  test('spreads out crowded nodes', () {
    final chain = _chain(6, 60);
    final layout = tidyLayout(chain, _positions(chain));

    expect(_minDistance(layout), greaterThan(150));
  });

  test('keeps connected nodes closer than unconnected ones', () {
    final chain = _chain(6, 60);
    final layout = tidyLayout(chain, _positions(chain));
    Offset at(int i) => layout[chain[i].id]!;

    final neighbour = (at(0) - at(1)).distance;
    final ends = (at(0) - at(5)).distance;
    expect(neighbour, lessThan(ends));
  });

  test('is deterministic', () {
    final chain = _chain(5, 10);
    expect(tidyLayout(chain, _positions(chain)),
        equals(tidyLayout(chain, _positions(chain))));
  });

  test('handles stacked, unplaced and empty input', () {
    expect(tidyLayout([], {}), isEmpty);

    final stacked = List.generate(4, (i) => Location(name: 'S$i'));
    final layout = tidyLayout(stacked, {});
    expect(layout.keys, unorderedEquals(stacked.map((l) => l.id)));
    expect(_minDistance(layout), greaterThan(150));
  });

  test('a large network fits on the canvas without overlaps', () {
    final random = math.Random(7);
    final locations = List.generate(
      60,
      (i) => Location(
        name: 'N$i',
        segment: LocationSegment.values[i % LocationSegment.values.length],
      )..updatePosition(
          random.nextDouble() * 200, random.nextDouble() * 200),
    );
    for (var i = 1; i < locations.length; i++) {
      final other = locations[random.nextInt(i)];
      locations[i].addConnection(other.id);
      other.addConnection(locations[i].id);
    }

    final layout = tidyLayout(locations, _positions(locations));

    for (final p in layout.values) {
      expect(p.dx.abs(), lessThanOrEqualTo(LocationGraphStyle.positionLimit));
      expect(p.dy.abs(), lessThanOrEqualTo(LocationGraphStyle.positionLimit));
    }
    // Comfortably more than a node's width apart.
    expect(_minDistance(layout), greaterThan(LocationGraphStyle.nodeSize * 1.5));
  });
}
