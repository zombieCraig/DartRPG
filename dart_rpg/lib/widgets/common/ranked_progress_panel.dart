import 'package:material_ui/material_ui.dart';
import '../../models/quest.dart';
import '../progress_track_widget.dart';

/// Progress track plus Decrease / Advance / Roll buttons for anything that
/// progresses by [QuestRank]: quests, network routes and connections.
class RankedProgressPanel extends StatelessWidget {
  final QuestRank rank;
  final int progressTicks;

  /// Label for the progress roll button on wide screens, e.g. 'Progress Roll'
  /// or 'Forge a Bond'. Phones always show 'Roll'.
  final String rollLabel;

  /// Called with the new tick count (0-40) when the track is tapped.
  final ValueChanged<int>? onTicksChanged;
  final VoidCallback? onProgressRoll;
  final VoidCallback? onAdvance;
  final VoidCallback? onDecrease;

  /// Whether the track and buttons are interactive. Callers pass false once
  /// the item is no longer active (completed, forsaken, burned, ...).
  final bool isEditable;

  const RankedProgressPanel({
    super.key,
    required this.rank,
    required this.progressTicks,
    required this.rollLabel,
    this.onTicksChanged,
    this.onProgressRoll,
    this.onAdvance,
    this.onDecrease,
    this.isEditable = true,
  });

  int get _progress => progressTicks ~/ 4;

  @override
  Widget build(BuildContext context) {
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    final scheme = Theme.of(context).colorScheme;

    Widget button({
      required IconData icon,
      required String label,
      required VoidCallback? onPressed,
      required Color background,
      required Color foreground,
      bool iconOnlyOnMobile = true,
    }) {
      final style = ElevatedButton.styleFrom(
        backgroundColor: background,
        foregroundColor: foreground,
        padding: isMobile && iconOnlyOnMobile
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
            : null,
      );
      if (isMobile && iconOnlyOnMobile) {
        return Tooltip(
          message: label,
          child: ElevatedButton(
            onPressed: onPressed,
            style: style,
            child: Icon(icon),
          ),
        );
      }
      return ElevatedButton.icon(
        icon: Icon(icon),
        label: Text(label),
        onPressed: onPressed,
        style: style,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ProgressTrackWidget(
            label: 'Progress',
            value: _progress,
            ticks: progressTicks,
            maxValue: 10,
            onTickChanged: isEditable ? onTicksChanged : null,
            isEditable: isEditable,
            showTicks: true,
          ),
        ),
        if (isEditable)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                button(
                  icon: Icons.remove,
                  label: 'Decrease',
                  onPressed: onDecrease,
                  background: scheme.errorContainer,
                  foreground: scheme.onErrorContainer,
                ),
                button(
                  icon: Icons.add,
                  label: 'Advance',
                  onPressed: onAdvance,
                  background: scheme.primaryContainer,
                  foreground: scheme.onPrimaryContainer,
                ),
                button(
                  icon: Icons.casino,
                  label: isMobile ? 'Roll' : rollLabel,
                  onPressed: onProgressRoll,
                  background: scheme.secondaryContainer,
                  foreground: scheme.onSecondaryContainer,
                  iconOnlyOnMobile: false,
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(rank.icon, color: rank.color, size: 16),
              const SizedBox(width: 8),
              Text(
                'Rank: ${rank.displayName}',
                style: TextStyle(color: rank.color, fontWeight: FontWeight.bold),
              ),
              const Spacer(),
              Text(
                'Progress: $_progress/10',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              const Icon(Icons.info_outline, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Each advance adds ${ticksDescription(rank)} based on rank',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @visibleForTesting
  static String ticksDescription(QuestRank rank) => switch (rank) {
        QuestRank.troublesome => '3 boxes (12 ticks)',
        QuestRank.dangerous => '2 boxes (8 ticks)',
        QuestRank.formidable => '1 box (4 ticks)',
        QuestRank.extreme => '2 ticks',
        QuestRank.epic => '1 tick',
      };
}
