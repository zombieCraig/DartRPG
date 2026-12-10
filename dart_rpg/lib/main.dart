import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'providers/settings_provider.dart';
import 'providers/game_provider.dart';
import 'providers/ai_config_provider.dart';
import 'providers/datasworn_provider.dart';
import 'providers/image_manager_provider.dart';
import 'providers/ai_image_provider.dart';
import 'providers/ai_text_provider.dart';
import 'screens/game_selection_screen.dart';
import 'utils/logging_service.dart';
import 'widgets/common/legacy_material_bridge.dart';
import 'services/openrouter_auth.dart';
import 'services/persistent_storage.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize logging service
  final logger = LoggingService();
  logger.info('Starting Fe-Runners Journal app', tag: 'Main');

  // Best effort: keep the browser from clearing saved games and images.
  unawaited(requestPersistentStorage());

  // Web: finish "Sign in with OpenRouter" if the page is the sign-in return.
  // Done before any game loads, so the new key is in place when it does.
  await OpenRouterAuth.completeRedirectSignIn()
      .timeout(const Duration(seconds: 20), onTimeout: () {});

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ChangeNotifierProvider(create: (_) => GameProvider()..attachLifecycleFlush()),
        ChangeNotifierProxyProvider<GameProvider, AiConfigProvider>(
          create: (context) => AiConfigProvider(context.read<GameProvider>()),
          update: (_, gameProvider, previous) => previous!..update(gameProvider),
        ),
        ChangeNotifierProvider(create: (_) => DataswornProvider()),
        ChangeNotifierProvider(create: (_) => ImageManagerProvider()..loadImages()),
        ChangeNotifierProvider(create: (_) => AiImageProvider()),
        ChangeNotifierProvider(create: (_) => AiTextProvider()),
      ],
      child: Builder(
        builder: (context) {
          // Connect the GameProvider and ImageManagerProvider
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final gameProvider = Provider.of<GameProvider>(context, listen: false);
            final imageManagerProvider = Provider.of<ImageManagerProvider>(context, listen: false);
            gameProvider.setImageManagerProvider(imageManagerProvider);
          });
          
          return Consumer<SettingsProvider>(
            builder: (context, settings, _) {
              return MaterialApp(
                title: 'Fe-Runners Journal',
                theme: settings.getTheme(false),
                darkTheme: settings.getTheme(true),
                themeMode: settings.themeMode,
                builder: (context, child) =>
                    LegacyMaterialBridge(child: child!),
                home: const GameSelectionScreen(),
                // Custom page transitions
                onGenerateRoute: (settings) {
                  // Only apply custom transitions if animations are enabled
                  if (!context.read<SettingsProvider>().enableAnimations) {
                    return null; // Use default transitions
                  }
                  
                  // Get the route settings
                  final name = settings.name;

                  // Handle specific named routes if needed
                  if (name == '/') {
                    return MaterialPageRoute(
                      builder: (_) => const GameSelectionScreen(),
                      settings: settings,
                    );
                  }
                  
                  // For other routes, return null to use the default behavior
                  return null;
                },
              );
            },
          );
        },
      ),
    );
  }
}
