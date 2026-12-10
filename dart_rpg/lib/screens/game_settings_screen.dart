import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../providers/ai_config_provider.dart';
import '../providers/game_provider.dart';
import '../providers/datasworn_provider.dart';
import '../widgets/sentient_ai_settings_widget.dart';
import '../widgets/ai_image_generation_settings_widget.dart';
import '../widgets/ai/ai_text_settings_widget.dart';
import '../widgets/truths_widget.dart';

class GameSettingsScreen extends StatefulWidget {
  const GameSettingsScreen({super.key});

  @override
  State<GameSettingsScreen> createState() => _GameSettingsScreenState();
}

class _GameSettingsScreenState extends State<GameSettingsScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Game Settings'),
      ),
      body: Consumer2<GameProvider, DataswornProvider>(
        builder: (context, gameProvider, dataswornProvider, _) {
          final game = gameProvider.currentGame;
          
          if (game == null) {
            return const Center(
              child: Text('No game selected'),
            );
          }
          
          return ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              // Game name
              ListTile(
                title: const Text('Game Name'),
                subtitle: Text(game.name),
              ),
              
              // World Truths settings
              TruthsWidget(
                game: game,
                gameProvider: gameProvider,
                truths: dataswornProvider.truths,
                initiallyExpanded: game.selectedTruths.isEmpty,
                showDividers: true,
                showHelpText: true,
              ),
              
              // Sentient AI settings
              SentientAiSettingsWidget(
                game: game,
                aiConfigProvider: context.read<AiConfigProvider>(),
                dataswornProvider: dataswornProvider,
                initiallyExpanded: false,
                showDividers: true,
                showHelpText: true,
              ),
              
              // AI Image Generation settings
              AiImageGenerationSettingsWidget(
                game: game,
                aiConfigProvider: context.read<AiConfigProvider>(),
                initiallyExpanded: false,
                showDividers: true,
                showHelpText: true,
              ),

              // AI text (oracle interpretation, Sentient AI voice)
              AiTextSettingsWidget(
                game: game,
                aiConfigProvider: context.read<AiConfigProvider>(),
              ),
              const Divider(),
              
              // Other game settings can be added here
            ],
          );
        },
      ),
    );
  }
}
