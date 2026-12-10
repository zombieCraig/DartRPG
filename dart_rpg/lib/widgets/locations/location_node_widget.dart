import 'package:material_ui/material_ui.dart';
import '../../models/location.dart';
import 'graph/location_graph_style.dart';

/// A location node on the graph: a fixed-size circle (or rounded square for
/// the rig) in the segment's colour, labelled with the location's initials.
class LocationNodeWidget extends StatelessWidget {
  /// The location to display
  final Location location;

  /// Whether the node matches the current search
  final bool isHighlighted;

  /// Whether the node is the selected one
  final bool isFocused;

  /// Whether the node is the rig location
  final bool isRig;

  /// Drives the rig's glow, from 0 to 1. Only the rig listens to it, so
  /// other nodes never rebuild for it. Null draws a steady glow.
  final Animation<double>? pulse;

  const LocationNodeWidget({
    super.key,
    required this.location,
    this.isHighlighted = false,
    this.isFocused = false,
    this.isRig = false,
    this.pulse,
  });

  @override
  Widget build(BuildContext context) {
    final fill = location.segment.color;
    final borderColor = isHighlighted || isFocused
        ? Colors.white
        : isRig
            ? Colors.blue.shade300
            : Colors.black;

    Widget node(double glow) => Container(
          width: LocationGraphStyle.nodeSize,
          height: LocationGraphStyle.nodeSize,
          alignment: Alignment.center,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: fill,
            shape: isRig ? BoxShape.rectangle : BoxShape.circle,
            borderRadius: isRig ? BorderRadius.circular(8) : null,
            border: Border.all(
              color: borderColor,
              width: isHighlighted || isFocused || isRig ? 3 : 2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withAlpha(77),
                spreadRadius: 1,
                blurRadius: 3,
                offset: const Offset(0, 2),
              ),
              if (isRig)
                BoxShadow(
                  color: Colors.blue.shade300.withAlpha((80 + 100 * glow).round()),
                  spreadRadius: 1 + 4 * glow,
                  blurRadius: 6 + 6 * glow,
                ),
            ],
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              LocationGraphStyle.initials(location.name),
              style: TextStyle(
                color: LocationGraphStyle.textColorOn(fill),
                fontWeight: FontWeight.bold,
                fontSize: 14,
              ),
            ),
          ),
        );

    final pulse = this.pulse;
    return Tooltip(
      message: '${location.name}\nTap to select\nDouble-tap to edit',
      waitDuration: const Duration(milliseconds: 500),
      child: isRig && pulse != null
          ? AnimatedBuilder(
              animation: pulse,
              builder: (context, _) => node(pulse.value),
            )
          : node(0.5),
    );
  }
}
