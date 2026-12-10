import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/game_summary.dart';
import '../providers/game_provider.dart';
import '../services/openrouter_auth.dart';
import '../transitions/navigation_service.dart';
import 'loading_screen.dart';
import 'new_game_screen.dart';
import 'settings_screen.dart';
import '../widgets/common/app_snackbar.dart';

class GameSelectionScreen extends StatelessWidget {
  const GameSelectionScreen({super.key});

  /// Reports the result of an OpenRouter sign-in the page returned from.
  void _showSignInNotice(BuildContext context) {
    final notice = OpenRouterAuth.pendingNotice;
    if (notice == null) return;
    OpenRouterAuth.pendingNotice = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      showAppSnackBar(context, notice,
          type: notice.startsWith('Connected') ? SnackType.success : SnackType.error);
    });
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 24),
        const Text(
          'Fe-Runners',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        const Text(
          'A solo RPG hacking game based on Ironsworn',
          style: TextStyle(fontSize: 16),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: Text(
            'Note: No data is stored on the server. All game data is stored locally on your computer.',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 24),
        const Divider(),
      ],
    );
  }

  Future<void> _importGame(BuildContext context) async {
    final gameProvider = context.read<GameProvider>();
    try {
      final game = await gameProvider.importGame();
      if (game == null || !context.mounted) return;
      unawaited(NavigationService().replaceWith(
        context,
        LoadingScreen(
          gameId: game.id,
          dataswornSource: game.dataswornSource,
          hasMainCharacter: gameProvider.currentGame?.mainCharacter != null,
        ),
      ));
    } catch (e) {
      if (context.mounted) {
        showAppSnackBar(context, 'Import failed: $e', type: SnackType.error);
      }
    }
  }

  Future<void> _backupAllGames(BuildContext context) async {
    try {
      final result = await context.read<GameProvider>().exportAllGames();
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

  @override
  Widget build(BuildContext context) {
    _showSignInNotice(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Select Game'),
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.upload_file),
            tooltip: 'Import game or backup',
            onPressed: () => _importGame(context),
          ),
          IconButton(
            icon: const Icon(Icons.backup),
            tooltip: 'Back up all games',
            onPressed: () => _backupAllGames(context),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () {
              final navigationService = NavigationService();
              navigationService.navigateTo(
                context,
                const SettingsScreen(),
              );
            },
          ),
        ],
      ),
      body: Selector<GameProvider,
          ({bool isLoading, String? error, int gamesCount})>(
        selector: (_, gp) => (
          isLoading: gp.isLoading,
          error: gp.error,
          gamesCount: gp.gameSummaries.length,
        ),
        builder: (context, data, _) {
          final gameProvider = context.read<GameProvider>();
          if (gameProvider.isLoading) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (gameProvider.error != null) {
            return Center(
              child: Text(
                'Error: ${gameProvider.error}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            );
          }

          if (gameProvider.gameSummaries.isEmpty) {
            return Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildHeader(context),
                    const Text(
                      'No Games Found',
                      style:
                          TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Create a new game to get started.',
                      style: TextStyle(fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 32),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Create New Game'),
                      onPressed: () {
                        final navigationService = NavigationService();
                        navigationService.navigateTo(
                          context,
                          const NewGameScreen(),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.upload_file),
                      label: const Text('Import Game'),
                      onPressed: () => _importGame(context),
                    ),
                  ],
                ),
              ),
            );
          }

          // One scrolling list (header included) so short or landscape
          // windows never squeeze the game list; capped width on desktop.
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 800),
              child: ListView(
                children: [
                  _buildHeader(context),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Your Games',
                          style: TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.add),
                          label: const Text('New Game'),
                          onPressed: () {
                            final navigationService = NavigationService();
                            navigationService.navigateTo(
                              context,
                              const NewGameScreen(),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  for (final summary in gameProvider.gameSummaries)
                    Builder(builder: (context) {
                      final isCurrentGame =
                          gameProvider.currentGame?.id == summary.id;

                      return Card(
                        elevation: isCurrentGame ? 4 : 1,
                        color: isCurrentGame
                            ? Theme.of(context).colorScheme.primaryContainer
                            : null,
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(16),
                          title: Text(
                            summary.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 8),
                              Text(
                                'Last played: ${_formatDate(summary.lastPlayedAt)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Sessions: ${summary.sessionCount}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Characters: ${summary.characterCount}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.delete),
                                tooltip: 'Delete game',
                                onPressed: () {
                                  _showDeleteConfirmation(context, gameProvider,
                                      summary.id, summary.name);
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.play_arrow),
                                tooltip: 'Open game',
                                onPressed: () => _openGame(context, summary),
                              ),
                            ],
                          ),
                          onTap: () => _openGame(context, summary),
                        ),
                      );
                    }),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openGame(BuildContext context, GameSummary summary) async {
    final gameProvider = context.read<GameProvider>();
    await gameProvider.switchGame(summary.id);
    if (!context.mounted) return;
    unawaited(NavigationService().replaceWith(
      context,
      LoadingScreen(
        gameId: summary.id,
        dataswornSource: summary.dataswornSource,
        hasMainCharacter: summary.hasMainCharacter,
      ),
    ));
  }

  String _formatDate(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  void _showDeleteConfirmation(
    BuildContext context,
    GameProvider gameProvider,
    String gameId,
    String gameName,
  ) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete Game'),
          content: Text(
              'Are you sure you want to delete "$gameName"? This action cannot be undone.'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
              },
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () {
                gameProvider.deleteGame(gameId);
                Navigator.pop(context);
              },
              child: Text(
                'Delete',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        );
      },
    );
  }
}
