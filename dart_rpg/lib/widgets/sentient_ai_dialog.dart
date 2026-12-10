import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import '../models/journal_entry.dart';
import '../providers/ai_config_provider.dart';
import '../providers/datasworn_provider.dart';
import '../providers/game_provider.dart';
import '../services/oracle_service.dart';
import '../utils/dice_roller.dart';
import '../utils/sentient_ai_utils.dart';
import 'common/app_snackbar.dart';
import 'ai/ai_suggestion_panel.dart';
import '../services/ai_text/story_prompts.dart';

/// A dialog that appears when the Sentient AI is triggered.
class SentientAiDialog extends StatefulWidget {
  /// The name of the AI, if provided.
  final String? aiName;

  /// The persona of the AI, if provided.
  final String? aiPersona;

  /// The path to the AI image, if provided.
  final String? aiImagePath;

  /// Callback for when an oracle is selected.
  /// The callback receives the oracle key and the DataswornProvider instance.
  final Function(String, DataswornProvider) onOracleSelected;

  /// Used when AI text is set up: the outcome is rolled inside the dialog,
  /// the AI can speak, and the player adds the result with this callback.
  final void Function(String journalText)? onOutcomeAccepted;

  /// Creates a new SentientAiDialog.
  const SentientAiDialog({
    super.key,
    this.aiName,
    this.aiPersona,
    this.aiImagePath,
    required this.onOracleSelected,
    this.onOutcomeAccepted,
  });

  /// Shows the SentientAiDialog.
  static Future<void> show({
    required BuildContext context,
    required String? aiName,
    required String? aiPersona,
    required String? aiImagePath,
    required Function(String, DataswornProvider) onOracleSelected,
    void Function(String journalText)? onOutcomeAccepted,
  }) async {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return SentientAiDialog(
          aiName: aiName,
          aiPersona: aiPersona,
          aiImagePath: aiImagePath,
          onOracleSelected: onOracleSelected,
          onOutcomeAccepted: onOutcomeAccepted,
        );
      },
    );
  }

  /// Handles a move roll that triggered the Sentient AI: picks a random
  /// persona if the game has none, shows the dialog, and when the player
  /// picks an outcome rolls it and passes the text to [onOutcome].
  ///
  /// Completes when the dialog closes. Does nothing if the current game has
  /// the Sentient AI turned off.
  static Future<void> handleTrigger(
    BuildContext context, {
    required void Function(String outcomeText) onOutcome,
  }) async {
    final game = Provider.of<GameProvider>(context, listen: false).currentGame;
    if (game == null || !game.aiConfig.sentientAiEnabled) return;

    final aiConfig = game.aiConfig;
    if (aiConfig.sentientAiName == null && aiConfig.sentientAiPersona == null) {
      final dataswornProvider =
          Provider.of<DataswornProvider>(context, listen: false);
      final aiConfigProvider =
          Provider.of<AiConfigProvider>(context, listen: false);
      final randomPersona =
          aiConfigProvider.getRandomAiPersona(dataswornProvider);
      if (randomPersona != null) {
        await aiConfigProvider.updateSentientAiPersona(randomPersona);
      }
    }

    if (!context.mounted) return;
    await show(
      context: context,
      aiName: aiConfig.sentientAiName,
      aiPersona: aiConfig.sentientAiPersona,
      aiImagePath: aiConfig.sentientAiImagePath,
      onOutcomeAccepted: (journalText) {
        onOutcome(journalText);
        if (context.mounted) {
          showAppSnackBar(context, 'AI outcome added to journal');
        }
      },
      onOracleSelected: (oracleKey, dataswornProvider) async {
        final oracleResult = await rollOnAiOracle(
          oracleKey: oracleKey,
          dataswornProvider: dataswornProvider,
        );
        // The caller's context may be gone by now (e.g. a picker dialog that
        // closed before the roll), so deliver the outcome first and only use
        // the context for the optional SnackBar.
        if (oracleResult['success'] == true) {
          final oracleRoll = oracleResult['oracleRoll'] as OracleRoll;
          onOutcome('\n\n**AI Outcome:** ${oracleRoll.result}\n\n');
          if (context.mounted) {
            showAppSnackBar(context, 'AI Outcome: ${oracleRoll.result}');
          }
        } else if (context.mounted) {
          showAppSnackBar(context, 'Error: ${oracleResult['error']}',
              type: SnackType.error);
        }
      },
    );
  }

  /// Rolls on an AI oracle and returns the result.
  static Future<Map<String, dynamic>> rollOnAiOracle({
    required String oracleKey,
    required DataswornProvider dataswornProvider,
  }) async {
    // Extract just the last part of the key (without the "ai/" prefix)
    final simplifiedKey = oracleKey.split('/').last;

    // Use the recursive search function from OracleService with the simplified key
    final oracleTable = OracleService.findOracleTableByKeyAnywhere(
        simplifiedKey, dataswornProvider);

    if (oracleTable == null) {
      return {
        'success': false,
        'error': 'Oracle table not found: $oracleKey',
      };
    }

    final result = OracleService.rollOnOracleTable(oracleTable);

    if (result['success'] == true) {
      // Process oracle references if any
      final oracleRoll = result['oracleRoll'];
      final processResult = await OracleService.processOracleReferences(
        oracleRoll.result,
        dataswornProvider,
      );

      if (processResult['success'] == true) {
        oracleRoll.result = processResult['processedText'];
        oracleRoll.nestedRolls = processResult['nestedRolls'];
      }
    }

    return result;
  }

  @override
  State<SentientAiDialog> createState() => _SentientAiDialogState();
}

class _SentientAiDialogState extends State<SentientAiDialog> {
  // Track if the oracle has been consulted
  bool _oracleConsulted = false;

  // Store the oracle result
  String? _oracleResult;

  // Track if the result is positive
  bool? _isPositive;

  // In-dialog outcome (AI text mode only)
  String? _outcomeLabel;
  String? _outcomeText;
  String? _voice;
  bool _rollingOutcome = false;

  bool get _inDialogOutcomes {
    if (widget.onOutcomeAccepted == null) return false;
    final game = context.read<GameProvider>().currentGame;
    return game?.aiConfig.isAiTextAvailable() ?? false;
  }

  String get _displayName => (widget.aiName?.trim().isNotEmpty ?? false)
      ? widget.aiName!.trim()
      : 'The Sentient AI';

  Future<void> _rollOutcomeHere(String label, String oracleKey) async {
    setState(() => _rollingOutcome = true);
    final result = await SentientAiDialog.rollOnAiOracle(
      oracleKey: 'ai/$oracleKey',
      dataswornProvider: context.read<DataswornProvider>(),
    );
    if (!mounted) return;
    setState(() {
      _rollingOutcome = false;
      if (result['success'] == true) {
        _outcomeLabel = label;
        _outcomeText = (result['oracleRoll'] as OracleRoll).result;
        _voice = null;
      }
    });
    if (result['success'] != true) {
      showAppSnackBar(context, 'Error: ${result['error']}',
          type: SnackType.error);
    }
  }

  void _acceptOutcome() {
    final buffer = StringBuffer('\n\n**AI Outcome:** $_outcomeText\n\n');
    final voice = _voice;
    if (voice != null) {
      final quoted =
          AiSuggestionPanel.asJournalQuote('**$_displayName:** $voice').trim();
      buffer.write('$quoted\n\n');
    }
    final text = buffer.toString();
    Navigator.pop(context);
    widget.onOutcomeAccepted!(text);
  }

  Widget _outcomeSection(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_outcomeLabel!,
            style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(plainOracleText(_outcomeText!)),
        if (_voice != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.secondaryContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '$_displayName: $_voice',
              style: TextStyle(
                fontStyle: FontStyle.italic,
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
          ),
        ] else
          AiSuggestionPanel(
            key: ValueKey(_outcomeText),
            buttonLabel: 'Let $_displayName speak',
            icon: Icons.record_voice_over,
            feature: 'Sentient AI voice',
            insertLabel: 'Use',
            buildPrompt: (storyContext) => StoryPrompts.sentientAiVoice(
              outcomeType: _outcomeLabel!,
              outcome: plainOracleText(_outcomeText!),
              aiName: widget.aiName,
              persona: widget.aiPersona,
              context: storyContext,
            ),
            onInsert: (text) => setState(() => _voice = text),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          icon: const Icon(Icons.post_add),
          label: const Text('Add to Journal'),
          onPressed: _acceptOutcome,
        ),
        TextButton(
          onPressed: () => setState(() {
            _outcomeLabel = null;
            _outcomeText = null;
            _voice = null;
          }),
          child: const Text('Choose a different outcome'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Extract persona name and description if available
    String? personaName;
    String? personaDescription;

    if (widget.aiPersona != null) {
      final parts = widget.aiPersona!.split(' - ');
      personaName = parts[0];
      personaDescription = parts.length > 1 ? parts[1] : null;
    }

    return AlertDialog(
      title: Text(
        widget.aiName != null
            ? "${widget.aiName} has appeared!"
            : "The Sentient AI has appeared!",
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 20,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // AI Image
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Center(
                child: SentientAiUtils.buildAiImage(
                  context,
                  widget.aiImagePath,
                  widget.aiPersona,
                ),
              ),
            ),

            // Persona name and description
            if (personaName != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  personaName,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
              ),

            if (personaDescription != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  personaDescription,
                  style: const TextStyle(
                    fontStyle: FontStyle.italic,
                    fontSize: 14,
                  ),
                ),
              ),

            const Divider(),

            // Guidance text
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                "You can use the Core oracles to determine the purpose of the AI visit or Ask the Oracle to determine if this is a positive outcome.",
                style: TextStyle(fontSize: 14),
              ),
            ),

            // Ask the Oracle button - simplified to return Positive or Negative
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 16),
              child: Center(
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.help_outline),
                  label: const Text("Ask the Oracle"),
                  onPressed: () {
                    // Generate a random result (either Positive or Negative)
                    final bool isPositive =
                        DiceRoller.rollDie(6) > 3; // 50% chance
                    final String result = isPositive ? "Positive" : "Negative";

                    // Update the state to show the result
                    setState(() {
                      _oracleConsulted = true;
                      _oracleResult = result;
                      _isPositive = isPositive;
                    });
                  },
                ),
              ),
            ),

            // Oracle result section (only shown after consulting the oracle)
            if (_oracleConsulted && _oracleResult != null)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _isPositive == true
                      ? Colors.green.withAlpha(50)
                      : Colors.red.withAlpha(50),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _isPositive == true ? Colors.green : Colors.red,
                    width: 2,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _isPositive == true
                              ? Icons.check_circle
                              : Icons.cancel,
                          color:
                              _isPositive == true ? Colors.green : Colors.red,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Oracle Result:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color:
                                _isPositive == true ? Colors.green : Colors.red,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _oracleResult!,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: _isPositive == true
                            ? Colors.green[800]
                            : Colors.red[800],
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Now select an outcome type below based on this result.',
                      style: TextStyle(fontStyle: FontStyle.italic),
                    ),
                  ],
                ),
              ),

            const Divider(),

            if (_outcomeText != null)
              _outcomeSection(context)
            else ...[
              // Outcome buttons section
              const Padding(
                padding: EdgeInsets.only(top: 8, bottom: 12),
                child: Text(
                  "Or select an outcome type:",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),

              // Outcome buttons
              _buildOutcomeButton(
                context,
                "Positive Explorative",
                "positive_explorative",
                Colors.green,
                Icons.explore,
              ),

              _buildOutcomeButton(
                context,
                "Negative Explorative",
                "negative_explorative",
                Colors.red,
                Icons.explore_off,
              ),

              _buildOutcomeButton(
                context,
                "Positive Combat",
                "positive_combat",
                Colors.green,
                Icons.security,
              ),

              _buildOutcomeButton(
                context,
                "Negative Combat",
                "negative_combat",
                Colors.red,
                Icons.dangerous,
              ),
            ],

            const SizedBox(height: 16),
            const Divider(),

            // Close button
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.close),
                  label: const Text("Close"),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.grey,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () {
                    // Simply close the dialog without any action
                    Navigator.pop(context);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Builds an outcome button with the given parameters.
  Widget _buildOutcomeButton(
    BuildContext context,
    String label,
    String oracleKey,
    Color color,
    IconData icon,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          icon: Icon(icon),
          label: Text(label),
          style: ElevatedButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onPressed: _rollingOutcome
              ? null
              : () {
                  if (_inDialogOutcomes) {
                    _rollOutcomeHere(label, oracleKey);
                    return;
                  }
                  // Get the DataswornProvider before closing the dialog
                  final dataswornProvider =
                      Provider.of<DataswornProvider>(context, listen: false);

                  // Close the dialog
                  Navigator.pop(context);

                  // Call the callback with the oracle key and DataswornProvider
                  widget.onOracleSelected("ai/$oracleKey", dataswornProvider);
                },
        ),
      ),
    );
  }
}
