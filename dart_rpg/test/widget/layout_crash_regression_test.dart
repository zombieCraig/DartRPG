import 'package:dart_rpg/models/location.dart';
import 'package:dart_rpg/widgets/common/app_image_widget.dart';
import 'package:dart_rpg/widgets/locations/graph/location_graph_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // The character details panel shows its portrait with
  // width: double.infinity; turning that into a decode size crashed with
  // "Infinity or NaN toInt" for any character with a picture.
  testWidgets('an image filling the available width builds', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            AppImageWidget(
              imageUrl: 'https://example.com/portrait.png',
              width: double.infinity,
              height: 200,
            ),
          ],
        ),
      ),
    ));
    expect(tester.takeException(), isNull);
    expect(find.byType(AppImageWidget), findsOneWidget);
  });

  // Opening a game whose locations have no saved position laid them out
  // while the graph was being built and saved the positions straight away,
  // which notified listeners mid-build ("setState() or markNeedsBuild()
  // called during build").
  testWidgets('laying out unplaced locations saves after the frame',
      (tester) async {
    final notifier = ValueNotifier<int>(0);
    final locations = [
      Location(name: 'Rig'),
      Location(name: 'Corp server', segment: LocationSegment.corpNet),
    ];
    final saved = <String, Offset>{};

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: notifier,
          builder: (context, _, __) => LocationGraphWidget(
            locations: locations,
            onLocationTap: (_) {},
            onLocationEdit: (_) {},
            onLocationMoved: (id, x, y) {
              saved[id] = Offset(x, y);
              // What GameProvider.updateLocationPosition does.
              locations.firstWhere((l) => l.id == id).updatePosition(x, y);
              notifier.value++;
            },
            onScaleChanged: (_) {},
          ),
        ),
      ),
    ));
    expect(tester.takeException(), isNull);

    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(saved.keys, unorderedEquals(locations.map((l) => l.id)));
    for (final location in locations) {
      expect(location.x, isNotNull);
      expect(location.y, isNotNull);
    }

    // Already-placed locations aren't saved again on the next layout.
    saved.clear();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: LocationGraphWidget(
          locations: locations,
          onLocationTap: (_) {},
          onLocationEdit: (_) {},
          onLocationMoved: (id, x, y) => saved[id] = Offset(x, y),
          onScaleChanged: (_) {},
        ),
      ),
    ));
    await tester.pump();
    expect(saved, isEmpty);

    await tester.pumpWidget(const SizedBox());
  });
}
