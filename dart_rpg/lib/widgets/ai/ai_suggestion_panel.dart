import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/ai_text_provider.dart';
import '../../providers/game_provider.dart';
import '../../services/ai_text/story_prompts.dart';
import '../common/app_snackbar.dart';
import '../journal/journal_insert_target.dart';

/// A button that asks the AI for text and shows the reply as a suggestion
/// the player can insert, regenerate or discard. Hidden unless the current
/// game has AI text set up.
class AiSuggestionPanel extends StatefulWidget {
  const AiSuggestionPanel({
    super.key,
    required this.buttonLabel,
    required this.feature,
    required this.buildPrompt,
    this.onInsert,
    this.icon = Icons.auto_awesome,
    this.maxTokens = 300,
    this.insertLabel = 'Insert',
  });

  /// Label of the button that accepts the suggestion.
  final String insertLabel;

  final String buttonLabel;
  final IconData icon;

  /// Short name for logs, e.g. "oracle interpretation".
  final String feature;
  final StoryPrompt Function(StoryContext context) buildPrompt;

  /// Receives the accepted text. When null the suggestion can be copied
  /// instead.
  final void Function(String text)? onInsert;
  final int maxTokens;

  /// Journal Markdown for an AI suggestion: a quote block, so it stands
  /// apart from the player's own writing.
  static String asJournalQuote(String text) {
    final quoted = text
        .trim()
        .split('\n')
        .map((line) => line.trim().isEmpty ? '>' : '> $line')
        .join('\n');
    return '\n\n$quoted\n\n';
  }

  @override
  State<AiSuggestionPanel> createState() => _AiSuggestionPanelState();
}

class _AiSuggestionPanelState extends State<AiSuggestionPanel> {
  bool _loading = false;
  String? _text;
  String? _error;

  Future<void> _generate() async {
    final game = context.read<GameProvider>().currentGame;
    if (game == null) return;
    final aiText = context.read<AiTextProvider>();
    final prompt = widget.buildPrompt(StoryContext.fromGame(
      game,
      currentText: JournalInsertTarget.current?.currentText?.call(),
    ));
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final text = await aiText.generate(
        game.aiConfig,
        prompt,
        feature: widget.feature,
        maxTokens: widget.maxTokens,
      );
      if (!mounted) return;
      setState(() => _text = text);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _discard() => setState(() {
        _text = null;
        _error = null;
      });

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showAppSnackBar(context, 'Copied to clipboard');
  }

  @override
  Widget build(BuildContext context) {
    final available = context.select<GameProvider, bool>(
        (p) => p.currentGame?.aiConfig.isAiTextAvailable() ?? false);
    if (!available) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final text = _text;

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (text == null)
            OutlinedButton.icon(
              icon: _loading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(widget.icon),
              label: Text(_loading ? 'Thinking…' : widget.buttonLabel),
              onPressed: _loading ? null : _generate,
            ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (text != null)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.auto_awesome,
                          size: 16,
                          color: theme.colorScheme.onSecondaryContainer),
                      const SizedBox(width: 6),
                      Text('AI suggestion',
                          style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSecondaryContainer)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SelectableText(
                    text,
                    style: TextStyle(
                        color: theme.colorScheme.onSecondaryContainer),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (widget.onInsert != null)
                        FilledButton.tonal(
                          onPressed: () {
                            widget.onInsert!(text);
                            _discard();
                          },
                          child: Text(widget.insertLabel),
                        )
                      else
                        FilledButton.tonal(
                          onPressed: () => _copy(text),
                          child: const Text('Copy'),
                        ),
                      TextButton(
                        onPressed: _loading ? null : _generate,
                        child: Text(_loading ? 'Thinking…' : 'Regenerate'),
                      ),
                      TextButton(
                        onPressed: _discard,
                        child: const Text('Discard'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
