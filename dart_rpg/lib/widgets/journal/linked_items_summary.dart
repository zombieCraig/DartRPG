import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import '../../providers/game_provider.dart';
import '../../providers/datasworn_provider.dart';
import '../../models/character.dart';
import '../../models/faction.dart';
import '../../models/location.dart';
import '../../models/journal_entry.dart';
import '../../utils/outcome_utils.dart';
import '../../widgets/common/app_image_widget.dart';
import '../common/legacy_material_bridge.dart';

class LinkedItemsSummary extends StatefulWidget {
  final JournalEntry journalEntry;
  final Function(String characterId)? onCharacterTap;
  final Function(String locationId)? onLocationTap;
  final Function(String factionId)? onFactionTap;
  final Function(MoveRoll moveRoll)? onMoveRollTap;
  final Function(OracleRoll oracleRoll)? onOracleRollTap;

  const LinkedItemsSummary({
    super.key,
    required this.journalEntry,
    this.onCharacterTap,
    this.onLocationTap,
    this.onFactionTap,
    this.onMoveRollTap,
    this.onOracleRollTap,
  });

  @override
  State<LinkedItemsSummary> createState() => _LinkedItemsSummaryState();
}

class _LinkedItemsSummaryState extends State<LinkedItemsSummary> {
  bool _isExpanded = false;
  List<Character> _linkedCharacters = [];
  List<Location> _linkedLocations = [];
  List<Faction> _linkedFactions = [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _computeLinkedItems();
  }

  @override
  void didUpdateWidget(LinkedItemsSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.journalEntry != widget.journalEntry) {
      _computeLinkedItems();
    }
  }

  void _computeLinkedItems() {
    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    final currentGame = gameProvider.currentGame;
    if (currentGame == null) {
      _linkedCharacters = [];
      _linkedLocations = [];
      _linkedFactions = [];
      return;
    }
    _linkedCharacters = currentGame.characters
        .where((c) => widget.journalEntry.linkedCharacterIds.contains(c.id))
        .toList();
    _linkedLocations = currentGame.locations
        .where((l) => widget.journalEntry.linkedLocationIds.contains(l.id))
        .toList();
    _linkedFactions = currentGame.factions
        .where((f) => widget.journalEntry.linkedFactionIds.contains(f.id))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final gameProvider = Provider.of<GameProvider>(context, listen: false);
    final currentGame = gameProvider.currentGame;

    if (currentGame == null) {
      return const SizedBox.shrink();
    }

    final linkedCharacters = _linkedCharacters;
    final linkedLocations = _linkedLocations;
    final linkedFactions = _linkedFactions;
    
    // Get move rolls
    final moveRolls = widget.journalEntry.moveRolls;
    
    // Get oracle rolls
    final oracleRolls = widget.journalEntry.oracleRolls;
    
    // Get embedded images
    final hasEmbeddedImages = widget.journalEntry.embeddedImages.isNotEmpty || 
                             widget.journalEntry.embeddedImageIds.isNotEmpty;
    
    // Check if there are any linked items
    final hasLinkedItems = linkedCharacters.isNotEmpty ||
                          linkedLocations.isNotEmpty ||
                          linkedFactions.isNotEmpty ||
                          moveRolls.isNotEmpty ||
                          oracleRolls.isNotEmpty ||
                          hasEmbeddedImages;
    
    if (!hasLinkedItems) {
      return const SizedBox.shrink();
    }
    
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          InkWell(
            onTap: () {
              setState(() {
                _isExpanded = !_isExpanded;
              });
            },
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const Icon(Icons.link),
                  const SizedBox(width: 8),
                  const Text(
                    'Linked Items',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${linkedCharacters.length + linkedLocations.length + linkedFactions.length + moveRolls.length + oracleRolls.length + widget.journalEntry.embeddedImages.length + widget.journalEntry.embeddedImageIds.length} items',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(_isExpanded ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
          
          // Content (when expanded)
          if (_isExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Characters
                  if (linkedCharacters.isNotEmpty) ...[
                    const Divider(),
                    const Text(
                      'Characters',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: linkedCharacters.map((character) {
                        final handle = character.handle ?? character.getHandle();
                        return ActionChip(
                          avatar: const Icon(Icons.person, size: 16),
                          label: Text(handle),
                          onPressed: () {
                            if (widget.onCharacterTap != null) {
                              widget.onCharacterTap!(character.id);
                            }
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  
                  // Locations
                  if (linkedLocations.isNotEmpty) ...[
                    const Divider(),
                    const Text(
                      'Locations',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: linkedLocations.map((location) {
                        return ActionChip(
                          avatar: const Icon(Icons.place, size: 16),
                          label: Text(location.name),
                          onPressed: () {
                            if (widget.onLocationTap != null) {
                              widget.onLocationTap!(location.id);
                            }
                          },
                        );
                      }).toList(),
                    ),
                  ],
                  
                  // Factions
                  if (linkedFactions.isNotEmpty) ...[
                    const Divider(),
                    const Text(
                      'Factions',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: linkedFactions.map((faction) {
                        return ActionChip(
                          avatar: const Icon(Icons.groups, size: 16),
                          label: Text(faction.name),
                          onPressed: () {
                            if (widget.onFactionTap != null) {
                              widget.onFactionTap!(faction.id);
                            }
                          },
                        );
                      }).toList(),
                    ),
                  ],

                  // Move Rolls
                  if (moveRolls.isNotEmpty) ...[
                    const Divider(),
                    const Text(
                      'Move Outcomes',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    ...moveRolls.map((moveRoll) {
                      final outcomeColor = getOutcomeColor(moveRoll.outcome);
                      
                      String subtitleText;
                      if (moveRoll.rollType == 'action_roll') {
                        // Action roll subtitle
                        String statInfo = moveRoll.stat != null ? '${moveRoll.stat} (${moveRoll.statValue})' : '';
                        String modifierInfo = moveRoll.modifier != null && moveRoll.modifier != 0 
                            ? '${moveRoll.modifier! > 0 ? '+' : ''}${moveRoll.modifier}' 
                            : '';
                        
                        subtitleText = moveRoll.outcome.toUpperCase();
                        
                        // Add Match indicator
                        if (moveRoll.isMatch && (moveRoll.outcome.contains('strong hit') || moveRoll.outcome.contains('miss'))) {
                          subtitleText += ' - MATCH!';
                        }
                        
                        // Add Momentum Burned indicator
                        if (moveRoll.momentumBurned) {
                          subtitleText += ' - MOMENTUM BURNED';
                        }
                        
                        subtitleText += ' - Action Die: ${moveRoll.actionDie}';
                        if (statInfo.isNotEmpty) {
                          subtitleText += ', $statInfo';
                        }
                        if (modifierInfo.isNotEmpty) {
                          subtitleText += ', Mod: $modifierInfo';
                        }
                        subtitleText += ' vs ${moveRoll.challengeDice.join(', ')}';
                      } else if (moveRoll.rollType == 'progress_roll') {
                        // Progress roll subtitle
                        subtitleText = moveRoll.outcome.toUpperCase();
                        
                        // Add Match indicator for progress rolls too
                        if (moveRoll.isMatch && (moveRoll.outcome.contains('strong hit') || moveRoll.outcome.contains('miss'))) {
                          subtitleText += ' - MATCH!';
                        }
                        
                        subtitleText += ' - Progress: ${moveRoll.progressValue} vs ${moveRoll.challengeDice.join(', ')}';
                      } else if (moveRoll.rollType == 'oracle_roll' && 
                                moveRoll.moveData != null && 
                                moveRoll.moveData!.containsKey('oracleResult')) {
                        // Oracle roll subtitle
                        subtitleText = 'Oracle Result: ${moveRoll.moveData!['oracleResult']}';
                      } else {
                        // No-roll move subtitle
                        subtitleText = 'Performed';
                      }
                      
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          getRollTypeIcon(moveRoll.rollType, moveRoll.outcome),
                          color: outcomeColor,
                        ),
                        title: Row(
                          children: [
                            Expanded(child: Text(moveRoll.moveName)),
                            // Add a match indicator icon if applicable
                            if (moveRoll.isMatch && (moveRoll.outcome.contains('strong hit') || moveRoll.outcome.contains('miss')))
                              Icon(
                                moveRoll.outcome.contains('strong hit') ? Icons.star : Icons.warning,
                                size: 16,
                                color: moveRoll.outcome.contains('strong hit') ? Colors.green[700] : Colors.red[700],
                              ),
                          ],
                        ),
                        subtitle: Text(subtitleText),
                        dense: true,
                      onTap: () {
                        if (widget.onMoveRollTap != null) {
                          widget.onMoveRollTap!(moveRoll);
                        } else {
                          // If no tap handler is provided, show a dialog with the move details
                          _showMoveDetailsDialog(context, moveRoll);
                        }
                      },
                      );
                    }),
                  ],
                  
                  // Oracle Rolls
                  if (oracleRolls.isNotEmpty) ...[
                    const Divider(),
                    const Text(
                      'Oracle Rolls',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 4),
                    ...oracleRolls.map((oracleRoll) {
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.casino),
                        title: Text(oracleRoll.oracleName),
                        subtitle: Text(
                          '${oracleRoll.result} (${oracleRoll.dice.join(', ')})',
                        ),
                        dense: true,
                      onTap: () {
                        if (widget.onOracleRollTap != null) {
                          widget.onOracleRollTap!(oracleRoll);
                        } else {
                          // If no tap handler is provided, show a dialog with the oracle details
                          _showOracleDetailsDialog(context, oracleRoll);
                        }
                      },
                      );
                    }),
                  ],
                  
                  // Embedded Images
                  if (widget.journalEntry.embeddedImages.isNotEmpty || 
                      widget.journalEntry.embeddedImageIds.isNotEmpty) ...[
                    const Divider(),
                    const Text(
                      'Images',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 120,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          // URL-based images
                          ...widget.journalEntry.embeddedImages.map((imageUrl) => 
                            Padding(
                              padding: const EdgeInsets.only(right: 8.0),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 120,
                                  height: 120,
                                  child: AppImageWidget(
                                    imageUrl: imageUrl,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          
                          // Locally stored images
                          ...widget.journalEntry.embeddedImageIds.map((imageId) => 
                            Padding(
                              padding: const EdgeInsets.only(right: 8.0),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 120,
                                  height: 120,
                                  child: AppImageWidget(
                                    imageId: imageId,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
  
  
  // Show a dialog with move details
  void _showMoveDetailsDialog(BuildContext context, MoveRoll moveRoll) {
    final dataswornProvider = Provider.of<DataswornProvider>(context, listen: false);
    final move = dataswornProvider.findMoveById(moveRoll.moveId ?? '');
    final description = moveRoll.resolveDescription(move);

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(moveRoll.moveName),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Outcome
                Row(
                  children: [
                    Text(
                      'Outcome: ${moveRoll.outcome.toUpperCase()}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: getOutcomeColor(moveRoll.outcome),
                      ),
                    ),
                    if (moveRoll.isMatch && 
                        (moveRoll.outcome.contains('strong hit') || moveRoll.outcome.contains('miss'))) ...[
                      const SizedBox(width: 8),
                      Icon(
                        moveRoll.outcome.contains('strong hit') ? Icons.star : Icons.warning,
                        size: 16,
                        color: moveRoll.outcome.contains('strong hit') ? Colors.green[700] : Colors.red[700],
                      ),
                    ],
                  ],
                ),
                
                // Momentum Burned indicator
                if (moveRoll.momentumBurned) ...[
                  const SizedBox(height: 4),
                  const Text(
                    'Momentum Burned',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.purple,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                
                // Roll details
                if (moveRoll.rollType == 'action_roll') ...[
                  Text('Action Die: ${moveRoll.actionDie}'),
                  if (moveRoll.stat != null)
                    Text('Stat: ${moveRoll.stat} (${moveRoll.statValue})'),
                  if (moveRoll.modifier != null && moveRoll.modifier != 0)
                    Text('Modifier: ${moveRoll.modifier! > 0 ? '+' : ''}${moveRoll.modifier}'),
                  Text('Challenge Dice: ${moveRoll.challengeDice.join(' and ')}'),
                ] else if (moveRoll.rollType == 'progress_roll') ...[
                  Text('Progress Value: ${moveRoll.progressValue}'),
                  Text('Challenge Dice: ${moveRoll.challengeDice.join(' and ')}'),
                ] else if (moveRoll.rollType == 'oracle_roll' && 
                           moveRoll.moveData != null && 
                           moveRoll.moveData!.containsKey('oracleResult')) ...[
                  Text(
                    'Oracle Result: ${moveRoll.moveData!['oracleResult']}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
                
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 16),
                
                // Move description
                if (description != null) ...[
                  const Text(
                    'Move Description:',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  MarkdownBody(
                    data: description,
                    styleSheet: markdownStyleSheetOf(context).copyWith(
                      p: Theme.of(context).textTheme.bodyMedium,
                    ),
                    selectable: true,
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
  
  // Show a dialog with oracle details
  void _showOracleDetailsDialog(BuildContext context, OracleRoll oracleRoll) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text(oracleRoll.oracleName),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Result: ${oracleRoll.result}'),
              Text('Dice: ${oracleRoll.dice.join(', ')}'),
              if (oracleRoll.oracleTable != null) ...[
                const SizedBox(height: 8),
                Text('Table: ${oracleRoll.oracleTable}'),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}
