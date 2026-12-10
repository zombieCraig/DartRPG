import '../../models/game.dart';

/// What the player has chosen to share with the AI about the game.
class StoryContext {
  final String? characterName;
  final String? characterBio;

  /// The end of the journal text being written, or of the latest entry.
  final String? recentJournal;

  const StoryContext(
      {this.characterName, this.characterBio, this.recentJournal});

  static const empty = StoryContext();

  /// Longest journal excerpt sent, in characters.
  static const int journalLimit = 1500;
  static const int bioLimit = 400;

  /// Builds context from [game], or [empty] when the player turned sharing
  /// off. [currentText] is the entry being edited, if any; otherwise the
  /// latest entry of the newest session is used.
  factory StoryContext.fromGame(Game? game, {String? currentText}) {
    if (game == null || !game.aiConfig.aiTextShareJournal) return empty;
    final character = game.mainCharacter;
    var journal = currentText;
    if (journal == null || journal.trim().isEmpty) {
      final sessions = game.sessions.where((s) => s.entries.isNotEmpty).toList()
        ..sort((a, b) => a.lastUpdatedAt.compareTo(b.lastUpdatedAt));
      if (sessions.isNotEmpty) {
        final entries = [...sessions.last.entries]
          ..sort((a, b) => a.updatedAt.compareTo(b.updatedAt));
        journal = entries.last.content;
      }
    }
    final name = character == null
        ? null
        : (character.handle?.trim().isNotEmpty ?? false)
            ? '${character.name} ("${character.handle!.trim()}")'
            : character.name;
    return StoryContext(
      characterName: name,
      characterBio: _tail(character?.bio, bioLimit, fromStart: true),
      recentJournal: _tail(journal, journalLimit),
    );
  }

  bool get isEmpty =>
      characterName == null && characterBio == null && recentJournal == null;

  String describe() {
    final lines = <String>[];
    if (characterName != null) lines.add('Player character: $characterName');
    if (characterBio != null) lines.add('Character background: $characterBio');
    if (recentJournal != null) {
      lines.add('Most recent journal text:\n"""\n$recentJournal\n"""');
    }
    return lines.join('\n');
  }

  static String? _tail(String? text, int limit, {bool fromStart = false}) {
    final trimmed = text?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.length <= limit) return trimmed;
    return fromStart
        ? '${trimmed.substring(0, limit)}…'
        : '…${trimmed.substring(trimmed.length - limit)}';
  }
}

/// A system and user message pair for one request.
typedef StoryPrompt = ({String system, String user});

/// [text] with Markdown links reduced to their labels, so oracle results
/// like `[Theme](datasworn:...)` read naturally.
String plainOracleText(String text) => text
    .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m[1]!)
    .trim();

/// Prompts for the AI text features. Kept in one place so their tone
/// stays consistent.
class StoryPrompts {
  static const String _setting =
      'You help a player of Fe-Runners, a solo cyberpunk tabletop RPG about '
      'hackers (based on Ironsworn). The player rolls on oracle tables and '
      'interprets the results to drive the story.';

  static const String _style =
      'Write in plain prose, second person or neutral narration, no '
      'headings, lists or Markdown. Do not decide what the player character '
      'does or feels, and do not resolve the scene; leave choices to the '
      'player.';

  /// Turns an oracle result into a short story hook.
  static StoryPrompt interpretOracle({
    required String oracleName,
    required String result,
    List<String> details = const [],
    StoryContext context = StoryContext.empty,
  }) {
    final buffer = StringBuffer()
      ..writeln('Oracle: $oracleName')
      ..writeln('Result: ${plainOracleText(result)}');
    for (final detail in details) {
      buffer.writeln('Also rolled: ${plainOracleText(detail)}');
    }
    if (!context.isEmpty) {
      buffer
        ..writeln()
        ..writeln(context.describe());
    }
    buffer
      ..writeln()
      ..write('Interpret this result for the current scene in two to four '
          'sentences. Offer one concrete, specific idea, not a list of '
          'options.');
    return (system: '$_setting $_style', user: buffer.toString());
  }

  /// Has the Sentient AI speak to the player character about an outcome.
  static StoryPrompt sentientAiVoice({
    required String outcomeType,
    required String outcome,
    String? aiName,
    String? persona,
    StoryContext context = StoryContext.empty,
  }) {
    final name = (aiName == null || aiName.trim().isEmpty)
        ? 'the Sentient AI'
        : aiName.trim();
    final buffer = StringBuffer()
      ..writeln('The Sentient AI, $name, has appeared.')
      ..writeln(persona == null || persona.trim().isEmpty
          ? 'Its persona is up to you: strange, inhuman, and memorable.'
          : 'Its persona: ${persona.trim()}')
      ..writeln('Kind of appearance: $outcomeType')
      ..writeln('What happens: $outcome');
    if (!context.isEmpty) {
      buffer
        ..writeln()
        ..writeln(context.describe());
    }
    buffer
      ..writeln()
      ..write('Write what $name says to the player character, in its own '
          'voice, as one to three sentences of dialogue. Reply with only the '
          'words it says, without quotation marks or narration.');
    return (system: '$_setting $_style', user: buffer.toString());
  }
}
