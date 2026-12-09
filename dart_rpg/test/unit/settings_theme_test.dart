import 'package:dart_rpg/providers/settings_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<SettingsProvider> loadWith(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final settings = SettingsProvider();
  await Future<void>.delayed(Duration.zero);
  return settings;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Theme mode', () {
    test('defaults to following the system', () async {
      final settings = await loadWith({});
      expect(settings.themeMode, ThemeMode.system);
    });

    test('migrates the legacy dark mode switch', () async {
      expect((await loadWith({'isDarkMode': true})).themeMode, ThemeMode.dark);
      expect((await loadWith({'isDarkMode': false})).themeMode, ThemeMode.light);
    });

    test('persists the selected mode', () async {
      final settings = await loadWith({});
      await settings.setThemeMode(ThemeMode.dark);
      final reloaded = await loadWith({
        'themeMode': (await SharedPreferences.getInstance()).getString('themeMode')!,
      });
      expect(reloaded.themeMode, ThemeMode.dark);
    });
  });

  group('Fonts', () {
    test('body text size matches the font size setting', () async {
      final theme = (await loadWith({'fontSize': 18.0})).getTheme(false);
      expect(theme.textTheme.bodyMedium!.fontSize, closeTo(18, 0.01));
    });

    test('unbundled fonts from older versions fall back to Roboto', () async {
      final settings = await loadWith({'fontFamily': 'Lato'});
      expect(settings.fontFamily, 'Roboto');
    });

    test('font size scales headings as well as body text', () async {
      final small = (await loadWith({'fontSize': 16.0})).getTheme(false);
      final large = (await loadWith({'fontSize': 24.0})).getTheme(false);
      expect(large.textTheme.titleLarge!.fontSize,
          closeTo(small.textTheme.titleLarge!.fontSize! * 1.5, 0.01));
      expect(large.textTheme.bodyMedium!.fontSize,
          closeTo(small.textTheme.bodyMedium!.fontSize! * 1.5, 0.01));
    });
  });
}
