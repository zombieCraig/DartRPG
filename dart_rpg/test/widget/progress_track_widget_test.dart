import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:dart_rpg/providers/settings_provider.dart';
import 'package:dart_rpg/widgets/progress_track_widget.dart';

void main() {
  for (final animations in [true, false]) {
    group('ProgressTrackWidget (animations: $animations)', () {
      late SettingsProvider settings;

      setUp(() async {
        SharedPreferences.setMockInitialValues({
          'enableAnimations': animations,
          'enableGlitchEffects': false,
          'enableGlowEffects': false,
        });
        settings = SettingsProvider();
        // Let the async settings load complete.
        await Future<void>.delayed(Duration.zero);
      });

      Future<List<int>> pumpTrack(
        WidgetTester tester, {
        required int ticks,
      }) async {
        final changes = <int>[];
        await tester.pumpWidget(
          ChangeNotifierProvider<SettingsProvider>.value(
            value: settings,
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  width: 400,
                  child: ProgressTrackWidget(
                    label: 'Progress',
                    value: ticks ~/ 4,
                    ticks: ticks,
                    onTickChanged: changes.add,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return changes;
      }

      Finder boxes() => find.descendant(
            of: find.byType(ProgressTrackWidget),
            matching: find.byType(GestureDetector),
          );

      testWidgets('tapping a filled box adds one tick instead of resetting',
          (tester) async {
        final changes = await pumpTrack(tester, ticks: 20);
        await tester.tap(boxes().first);
        expect(changes, [21]);
      });

      testWidgets('tapping a far empty box adds only one tick', (tester) async {
        final changes = await pumpTrack(tester, ticks: 0);
        await tester.tap(boxes().last);
        expect(changes, [1]);
      });

      testWidgets('long-press removes one tick', (tester) async {
        final changes = await pumpTrack(tester, ticks: 9);
        await tester.longPress(boxes().first);
        expect(changes, [8]);
      });

      testWidgets('does not exceed max or go below zero', (tester) async {
        var changes = await pumpTrack(tester, ticks: 40);
        await tester.tap(boxes().first);
        expect(changes, isEmpty);

        changes = await pumpTrack(tester, ticks: 0);
        await tester.longPress(boxes().first);
        expect(changes, isEmpty);
      });
    });
  }
}
