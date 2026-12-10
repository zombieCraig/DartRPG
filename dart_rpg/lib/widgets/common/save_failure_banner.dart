import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/game_provider.dart';
import 'app_snackbar.dart';

/// Shows a persistent banner while the most recent save failed, with actions
/// to retry or export a backup so the player doesn't lose their work.
class SaveFailureBanner extends StatelessWidget {
  const SaveFailureBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final gameProvider = context.read<GameProvider>();
    return ValueListenableBuilder<String?>(
      valueListenable: gameProvider.saveFailure,
      builder: (context, message, _) {
        if (message == null) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        return MaterialBanner(
          backgroundColor: scheme.errorContainer,
          leading: Icon(Icons.warning_amber, color: scheme.onErrorContainer),
          content: Text(
            message,
            style: TextStyle(color: scheme.onErrorContainer),
          ),
          actions: [
            TextButton(
              onPressed: () => gameProvider.saveGame(),
              child: const Text('Retry'),
            ),
            TextButton(
              onPressed: () => _exportBackup(context, gameProvider),
              child: const Text('Export backup'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _exportBackup(
      BuildContext context, GameProvider gameProvider) async {
    final game = gameProvider.currentGame;
    if (game == null) return;
    try {
      final result = await gameProvider.exportGame(game.id);
      if (result != null && context.mounted) {
        showAppSnackBar(
          context,
          'Backup saved to ${result.locationDescription}',
          type: SnackType.success,
        );
      }
    } catch (e) {
      if (context.mounted) {
        showAppSnackBar(context, 'Backup failed: $e', type: SnackType.error);
      }
    }
  }
}
