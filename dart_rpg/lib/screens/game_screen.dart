import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../providers/game_provider.dart';
import '../models/game.dart';
import '../transitions/navigation_service.dart';
import 'journal_screen.dart';
import 'character_screen.dart';
import 'location_screen.dart';
import 'quests_screen.dart';
import 'reference_screen.dart';
import 'settings_screen.dart';
import 'game_settings_screen.dart';
import '../widgets/common/app_snackbar.dart';
import '../widgets/common/save_failure_banner.dart';

class GameScreen extends StatefulWidget {
  final String gameId;
  final int initialTabIndex;
  final int initialSubTabIndex;

  const GameScreen({
    super.key,
    required this.gameId,
    this.initialTabIndex = 1, // Default to Character tab
    this.initialSubTabIndex = 0,
  });

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  late int _selectedIndex;

  /// Width at which the bottom bar becomes a side navigation rail.
  static const double _railBreakpoint = 840;

  /// Max width for list-style tabs so text and cards don't stretch across
  /// wide monitors.
  static const double _maxContentWidth = 1000;

  static const _destinations = [
    (icon: Icons.book_outlined, selectedIcon: Icons.book, label: 'Journal'),
    (icon: Icons.person_outline, selectedIcon: Icons.person, label: 'Characters'),
    (icon: Icons.place_outlined, selectedIcon: Icons.place, label: 'Locations'),
    (icon: Icons.task_alt_outlined, selectedIcon: Icons.task_alt, label: 'Quests'),
    (icon: Icons.menu_book_outlined, selectedIcon: Icons.menu_book, label: 'Reference'),
  ];

  void _selectTab(int index) => setState(() => _selectedIndex = index);
  
  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialTabIndex;
    
    // Only apply the main character logic if we're using the default tab index
    if (widget.initialTabIndex == 1) {
      // Delay to ensure the game provider is initialized
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final gameProvider = Provider.of<GameProvider>(context, listen: false);
        final game = gameProvider.currentGame;
        if (game == null) return;

        // Check if there's a main character
        final hasMainCharacter = game.mainCharacter != null;

        // If there's a main character, go to Journal tab, otherwise stay on Character tab
        if (hasMainCharacter) {
          setState(() {
            _selectedIndex = 0;
          });
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Selector<GameProvider, String?>(
      selector: (_, gp) => gp.currentGame?.name,
      builder: (context, gameName, _) {
        if (gameName == null) {
          return const Center(child: Text('Game not found'));
        }
        final gameProvider = context.read<GameProvider>();
        final game = gameProvider.currentGame!;

        return Scaffold(
          appBar: AppBar(
            title: Text(gameName),
            actions: [
              IconButton(
                icon: const Icon(Icons.save_alt),
                tooltip: 'Export Game',
                onPressed: () => _exportGame(context, gameProvider, game),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.settings),
                tooltip: 'Settings',
                onSelected: (value) {
                  final navigationService = NavigationService();
                  if (value == 'app_settings') {
                    navigationService.navigateTo(
                      context,
                      const SettingsScreen(),
                    );
                  } else if (value == 'game_settings') {
                    navigationService.navigateTo(
                      context,
                      const GameSettingsScreen(),
                    );
                  }
                },
                itemBuilder: (context) => [
                  const PopupMenuItem<String>(
                    value: 'game_settings',
                    child: Row(
                      children: [
                        Icon(Icons.videogame_asset),
                        SizedBox(width: 8),
                        Text('Game Settings'),
                      ],
                    ),
                  ),
                  const PopupMenuItem<String>(
                    value: 'app_settings',
                    child: Row(
                      children: [
                        Icon(Icons.app_settings_alt),
                        SizedBox(width: 8),
                        Text('App Settings'),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= _railBreakpoint;
              // Keep the same Row structure at every width so crossing the
              // breakpoint only adds/removes the rail and never recreates the
              // active tab (which would reset its state, e.g. sub-tabs).
              return Row(
                children: [
                  if (wide) ...[
                    NavigationRail(
                      selectedIndex: _selectedIndex,
                      onDestinationSelected: _selectTab,
                      labelType: NavigationRailLabelType.all,
                      // Short landscape windows can't fit every destination.
                      scrollable: true,
                      destinations: [
                        for (final d in _destinations)
                          NavigationRailDestination(
                            icon: Icon(d.icon),
                            selectedIcon: Icon(d.selectedIcon),
                            label: Text(d.label),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                  ],
                  Expanded(
                    key: const ValueKey('game-content'),
                    child: Column(
                      children: [
                        const SaveFailureBanner(),
                        Expanded(child: _buildBody(context, game, gameProvider)),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          bottomNavigationBar: MediaQuery.sizeOf(context).width >= _railBreakpoint
              ? null
              : NavigationBar(
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: _selectTab,
                  destinations: [
                    for (final d in _destinations)
                      NavigationDestination(
                        icon: Icon(d.icon),
                        selectedIcon: Icon(d.selectedIcon),
                        label: d.label,
                      ),
                  ],
                ),
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, Game game, GameProvider gameProvider) {
    final tab = _buildTab(context, game, gameProvider);
    if (_selectedIndex == 2) return tab; // Location graph uses full width
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxContentWidth),
        child: tab,
      ),
    );
  }

  Widget _buildTab(BuildContext context, Game game, GameProvider gameProvider) {
    switch (_selectedIndex) {
      case 0:
        return JournalScreen(
          gameId: game.id,
          onNavigateToQuests: () => setState(() { _selectedIndex = 3; }),
        );
      case 1:
        return CharacterScreen(gameId: game.id);
      case 2:
        return LocationScreen(gameId: game.id);
      case 3:
        return QuestsScreen(gameId: game.id);
      case 4:
        return ReferenceScreen(initialSubTabIndex: widget.initialSubTabIndex);
      default:
        return const Center(child: Text('Unknown screen'));
    }
  }

  Future<void> _exportGame(
    BuildContext context,
    GameProvider gameProvider,
    Game game,
  ) async {
    try {
      final result = await gameProvider.exportGame(game.id);
      if (result != null && context.mounted) {
        showAppSnackBar(
          context,
          'Game exported to ${result.locationDescription}',
          type: SnackType.success,
        );
      }
    } catch (e) {
      if (context.mounted) {
        showAppSnackBar(context, 'Failed to export game: $e',
            type: SnackType.error);
      }
    }
  }
}
