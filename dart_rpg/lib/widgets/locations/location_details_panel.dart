import 'package:material_ui/material_ui.dart';
import '../../models/location.dart';

/// A card about the selected location, shown over the bottom of the map:
/// name, segment, description, connections and quick actions.
class LocationDetailsPanel extends StatelessWidget {
  final Location location;

  /// Locations this one is connected to.
  final List<Location> connections;

  final bool isRig;

  final VoidCallback onEdit;
  final VoidCallback onConnect;
  final VoidCallback onCenter;
  final VoidCallback onClose;

  /// Called when a connection chip is tapped.
  final void Function(String locationId) onSelectConnection;

  /// Called when a connection chip's remove button is tapped.
  final void Function(String locationId) onDisconnect;

  const LocationDetailsPanel({
    super.key,
    required this.location,
    required this.connections,
    required this.onEdit,
    required this.onConnect,
    required this.onCenter,
    required this.onClose,
    required this.onSelectConnection,
    required this.onDisconnect,
    this.isRig = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final segment = location.segment;
    final description = location.description?.trim() ?? '';

    return Card(
      elevation: 6,
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isRig ? Icons.computer : segment.icon,
                  color: segment.color,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    location.name,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  isRig ? 'Rig · ${segment.displayName}' : segment.displayName,
                  style: theme.textTheme.labelMedium,
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Close',
                  visualDensity: VisualDensity.compact,
                  onPressed: onClose,
                ),
              ],
            ),
            if (description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: connections.isEmpty
                      ? Text(
                          'No connections yet',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(fontStyle: FontStyle.italic),
                        )
                      : Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            for (final other in connections)
                              InputChip(
                                avatar: CircleAvatar(
                                  backgroundColor: other.segment.color,
                                  radius: 6,
                                ),
                                label: Text(other.name),
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Show ${other.name}',
                                onPressed: () => onSelectConnection(other.id),
                                deleteButtonTooltipMessage: 'Disconnect',
                                onDeleted: () => onDisconnect(other.id),
                              ),
                          ],
                        ),
                ),
              ),
            ),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  icon: const Icon(Icons.center_focus_strong, size: 18),
                  label: const Text('Center'),
                  onPressed: onCenter,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.link, size: 18),
                  label: const Text('Connect'),
                  onPressed: onConnect,
                ),
                TextButton.icon(
                  icon: const Icon(Icons.edit, size: 18),
                  label: const Text('Edit'),
                  onPressed: onEdit,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
