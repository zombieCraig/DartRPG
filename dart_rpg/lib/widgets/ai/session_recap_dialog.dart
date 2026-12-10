import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/ai_config.dart';
import '../../models/session.dart';
import '../../providers/game_provider.dart';
import '../../services/ai_text/story_prompts.dart';
import '../common/app_snackbar.dart';
import 'ai_suggestion_panel.dart';

/// Writes an AI recap of a session, which the player can save as a new
/// journal entry.
class SessionRecapDialog extends StatelessWidget {
  const SessionRecapDialog({super.key, required this.session});

  final Session session;

  static Future<void> show(BuildContext context, Session session) =>
      showDialog<void>(
        context: context,
        builder: (_) => SessionRecapDialog(session: session),
      );

  /// The text saved as a journal entry.
  static String entryText(String recap) => '**Session recap**\n\n$recap';

  @override
  Widget build(BuildContext context) {
    final provider = context.select<GameProvider, String?>(
        (p) => p.currentGame?.aiConfig.aiTextProvider);
    final entries = [...session.entries]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    return AlertDialog(
      title: Text('Recap: ${session.title}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(provider == AiConfig.onDeviceProvider
                  ? "The browser's built-in model reads this session's "
                      '${entries.length} journal entries and writes a short '
                      'recap. Nothing leaves this computer.'
                  : "This sends the session's ${entries.length} journal "
                      'entries to your AI service and writes a short recap. '
                      'Nothing is saved unless you choose.'),
              AiSuggestionPanel(
                buttonLabel: 'Write recap',
                feature: 'session recap',
                insertLabel: 'Save as journal entry',
                maxTokens: 500,
                buildPrompt: (storyContext) => StoryPrompts.sessionRecap(
                  sessionTitle: session.title,
                  entries: [for (final e in entries) e.content],
                  context: storyContext,
                ),
                onInsert: (text) async {
                  final gameProvider = context.read<GameProvider>();
                  final navigator = Navigator.of(context);
                  try {
                    await gameProvider.createJournalEntry(entryText(text));
                    navigator.pop();
                    if (context.mounted) {
                      showAppSnackBar(context, 'Recap saved to the journal',
                          type: SnackType.success);
                    }
                  } catch (e) {
                    if (context.mounted) {
                      showAppSnackBar(context, 'Could not save the recap: $e',
                          type: SnackType.error);
                    }
                  }
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
