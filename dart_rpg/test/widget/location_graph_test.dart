import 'dart:math' as math;

import 'package:dart_rpg/models/location.dart';
import 'package:dart_rpg/widgets/locations/graph/location_graph_widget.dart';
import 'package:dart_rpg/widgets/locations/graph/location_graph_style.dart';
import 'package:dart_rpg/widgets/locations/location_edge_painter.dart';
import 'package:dart_rpg/widgets/locations/location_node_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Pumps a graph of [locations]; [rebuild] re-pumps it with the same list,
/// the way LocationScreen does after a location or connection changes.
Future<void Function()> _pumpGraph(
  WidgetTester tester,
  List<Location> locations, {
  void Function(String id, double x, double y)? onLocationMoved,
  void Function(Map<String, Offset> positions)? onLocationsMoved,
}) async {
  var generation = 0;
  late StateSetter setOuterState;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(builder: (context, setState) {
        setOuterState = setState;
        return LocationGraphWidget(
          // Changes on every rebuild so the widget gets didUpdateWidget.
          searchQuery: 'gen$generation',
          locations: locations,
          onLocationTap: (_) {},
          onLocationEdit: (_) {},
          onLocationMoved: onLocationMoved ?? (_, __, ___) {},
          onLocationsMoved: onLocationsMoved,
        );
      }),
    ),
  ));
  await tester.pump();
  return () => setOuterState(() => generation++);
}

TransformationController _view(WidgetTester tester) =>
    tester.widget<InteractiveViewer>(find.byType(InteractiveViewer))
        .transformationController!;

/// The Positioned holding the node (not the name under it) labelled [label].
Positioned _nodeBox(WidgetTester tester, String label) =>
    tester.widget<Positioned>(find
        .ancestor(
          of: find.ancestor(
              of: find.text(label), matching: find.byType(LocationNodeWidget)),
          matching: find.byType(Positioned),
        )
        .first);

LocationEdgePainter _edgePainter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((p) => p.painter)
    .whereType<LocationEdgePainter>()
    .single;

void main() {
  testWidgets('saved positions are kept when the graph is built',
      (tester) async {
    final a = Location(name: 'Alpha')..updatePosition(123, 45);
    final b = Location(name: 'Bravo')..updatePosition(-300, 200);
    final saved = <String, Offset>{};

    await _pumpGraph(tester, [a, b],
        onLocationsMoved: saved.addAll,
        onLocationMoved: (id, x, y) => saved[id] = Offset(x, y));

    expect(saved, isEmpty);
    expect((a.x, a.y), equals((123.0, 45.0)));
    expect((b.x, b.y), equals((-300.0, 200.0)));
    expect(_nodeBox(tester, 'Al').left, equals(123 + 1000));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('only unplaced locations are laid out, saved in one batch',
      (tester) async {
    final placed = Location(name: 'Placed')..updatePosition(10, 20);
    final unplaced = [Location(name: 'One'), Location(name: 'Two')];
    final batches = <Map<String, Offset>>[];

    await _pumpGraph(tester, [placed, ...unplaced],
        onLocationsMoved: batches.add);

    expect(batches, hasLength(1));
    expect(batches.single.keys,
        unorderedEquals(unplaced.map((l) => l.id)));
    expect((placed.x, placed.y), equals((10.0, 20.0)));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new connection in the same list is drawn without a new key',
      (tester) async {
    final a = Location(name: 'Alpha')..updatePosition(0, 0);
    final b = Location(name: 'Bravo')..updatePosition(200, 0);
    final locations = [a, b];
    final rebuild = await _pumpGraph(tester, locations);

    // Pan the view so we can check it survives the update.
    _view(tester).value = Matrix4.translationValues(-321, -123, 0);
    await tester.pump();

    a.addConnection(b.id);
    b.addConnection(a.id);
    final c = Location(name: 'Charlie')..updatePosition(-200, 0);
    locations.add(c);
    rebuild();
    await tester.pump();

    expect(find.text('Ch'), findsOneWidget);
    expect(_edgePainter(tester).edges, hasLength(1));
    expect(_view(tester).value.getTranslation().x, equals(-321));
    expect((a.x, b.x), equals((0.0, 200.0)));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dragging a node follows the pointer when zoomed in',
      (tester) async {
    final a = Location(name: 'Alpha')..updatePosition(0, 0);
    await _pumpGraph(tester, [a]);

    // Zoomed to 2x with node Alpha in view.
    _view(tester).value = Matrix4.identity()
      ..setEntry(0, 0, 2)
      ..setEntry(1, 1, 2)
      ..setEntry(2, 2, 2)
      ..setEntry(0, 3, -1800)
      ..setEntry(1, 3, -1800);
    await tester.pump();

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('Al')));
    // Past the touch slop, which is measured in graph units (60 px = 30).
    await gesture.moveBy(const Offset(60, 0));
    await tester.pump();
    final before = _nodeBox(tester, 'Al').left!;

    await gesture.moveBy(const Offset(100, 0));
    // One frame is enough: no timer stands between a move and a redraw.
    await tester.pump();
    final after = _nodeBox(tester, 'Al').left!;
    await gesture.up();
    await tester.pump(const Duration(seconds: 1)); // let gesture timers end

    // 100 screen pixels at 2x is 50 graph units.
    expect(after - before, closeTo(50, 0.01));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('zoom buttons keep the centre of the view and follow pinches',
      (tester) async {
    final a = Location(name: 'Alpha')..updatePosition(0, 0);
    await _pumpGraph(tester, [a]);

    // As if the user had pinched out to 0.4x.
    _view(tester).value = Matrix4.identity()
      ..setEntry(0, 0, 0.4)
      ..setEntry(1, 1, 0.4)
      ..setEntry(2, 2, 0.4)
      ..setEntry(0, 3, -50)
      ..setEntry(1, 3, -70);
    await tester.pump();

    final viewer = tester.getSize(find.byType(InteractiveViewer));
    final centre = viewer.center(Offset.zero);
    final sceneCentre = _view(tester).toScene(centre);

    await tester.tap(find.byIcon(Icons.zoom_in));
    await tester.pump();

    expect(_view(tester).value.getMaxScaleOnAxis(), closeTo(0.5, 1e-9));
    final after = _view(tester).toScene(centre);
    expect(after.dx, closeTo(sceneCentre.dx, 1e-6));
    expect(after.dy, closeTo(sceneCentre.dy, 1e-6));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('every node is the same size, whatever its name',
      (tester) async {
    final short = Location(name: 'X')..updatePosition(0, 0);
    final long = Location(name: 'A Very Long Location Name Indeed')
      ..updatePosition(200, 0);
    await _pumpGraph(tester, [short, long]);

    for (final label in ['X', 'AVL']) {
      final node = find.ancestor(
          of: find.text(label), matching: find.byType(LocationNodeWidget));
      // getSize is the size on the canvas, before the view's zoom.
      expect(tester.getSize(node),
          equals(const Size.square(LocationGraphStyle.nodeSize)));
    }

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an idle map with no grid and no rig schedules no frames',
      (tester) async {
    final a = Location(name: 'Alpha')..updatePosition(0, 0);
    await _pumpGraph(tester, [a]);
    expect(tester.binding.hasScheduledFrame, isTrue); // grid animating

    await tester.tap(find.byIcon(Icons.grid_3x3));
    // Settles only if nothing keeps animating once the button's ripple ends.
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion keeps the grid still', (tester) async {
    final a = Location(name: 'Alpha')..updatePosition(0, 0);
    await tester.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Scaffold(
          body: LocationGraphWidget(
            locations: [a],
            onLocationTap: (_) {},
            onLocationEdit: (_) {},
            onLocationMoved: (_, __, ___) {},
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);

    await tester.pumpWidget(const SizedBox());
  });

  group('Tidy layout', () {
    /// Four connected locations crowded 10 units apart.
    List<Location> crowded() {
      final locations = List.generate(
          4, (i) => Location(name: 'T$i')..updatePosition(i * 10.0, 0));
      for (var i = 0; i < 3; i++) {
        locations[i].addConnection(locations[i + 1].id);
        locations[i + 1].addConnection(locations[i].id);
      }
      return locations;
    }

    double minDistance(Iterable<Offset> points) {
      final list = points.toList();
      var best = double.infinity;
      for (var i = 0; i < list.length; i++) {
        for (var j = i + 1; j < list.length; j++) {
          best = math.min(best, (list[i] - list[j]).distance);
        }
      }
      return best;
    }

    testWidgets('glides nodes apart, saves once and can be undone',
        (tester) async {
      final locations = crowded();
      final before = {for (final l in locations) l.id: Offset(l.x!, l.y!)};
      final batches = <Map<String, Offset>>[];
      await _pumpGraph(tester, locations, onLocationsMoved: batches.add);

      await tester.tap(find.byIcon(Icons.auto_fix_high));
      await tester.pump(); // the glide's clock starts on this frame
      await tester.pump(const Duration(milliseconds: 300));
      expect(batches, isEmpty, reason: 'saved only when the glide ends');

      await tester.pump(const Duration(milliseconds: 500));
      expect(batches, hasLength(1));
      expect(batches.single.keys, unorderedEquals(before.keys));
      expect(minDistance(batches.single.values), greaterThan(150));
      expect(_nodeBox(tester, 'T0').left,
          equals(batches.single[locations[0].id]!.dx + 1000));

      await tester.pump();
      expect(find.text('Layout tidied'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1)); // snack bar slides in
      await tester.tap(find.text('Undo'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(batches, hasLength(2));
      expect(batches.last, equals(before));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5)); // snack bar timer
    });

    testWidgets('jumps straight there with reduced motion', (tester) async {
      final locations = crowded();
      final batches = <Map<String, Offset>>[];
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: LocationGraphWidget(
              locations: locations,
              onLocationTap: (_) {},
              onLocationEdit: (_) {},
              onLocationMoved: (_, __, ___) {},
              onLocationsMoved: batches.add,
            ),
          ),
        ),
      ));
      await tester.pump();

      await tester.tap(find.byIcon(Icons.auto_fix_high));
      await tester.pump();
      expect(batches, hasLength(1));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('closing the map mid-glide still saves the tidy layout',
        (tester) async {
      final locations = crowded();
      final batches = <Map<String, Offset>>[];
      await _pumpGraph(tester, locations, onLocationsMoved: batches.add);

      await tester.tap(find.byIcon(Icons.auto_fix_high));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpWidget(const SizedBox());

      expect(batches, hasLength(1));
      expect(minDistance(batches.single.values), greaterThan(150));
    });
  });
}
