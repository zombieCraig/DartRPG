import '../../models/journal_entry.dart';

/// The journal entry open for editing, if any.
///
/// Dialogs opened from links in move text (for example "Pay the Price" in a
/// roll result) live on the root navigator, outside the editor's widget tree,
/// so they can't be handed the editor's callbacks. They use this to add their
/// results to the entry being written.
class JournalInsertTarget {
  JournalInsertTarget({
    required this.insertText,
    required this.addOracleRoll,
    required this.isActive,
    this.currentText,
  });

  /// The entry's text as typed so far, for AI context.
  final String Function()? currentText;

  /// Inserts text at the editor's cursor.
  final void Function(String text) insertText;

  /// Attaches an oracle roll to the entry.
  final void Function(OracleRoll roll) addOracleRoll;

  /// Whether the editor can take insertions right now (mounted and editing).
  final bool Function() isActive;

  static JournalInsertTarget? _registered;

  /// The editor to insert into, or null when no entry is being edited.
  static JournalInsertTarget? get current {
    final target = _registered;
    return target != null && target.isActive() ? target : null;
  }

  static void register(JournalInsertTarget target) => _registered = target;

  /// Clears the target, unless a newer editor has already replaced it.
  static void unregister(JournalInsertTarget target) {
    if (identical(_registered, target)) _registered = null;
  }
}
