# Location Graph

The Locations tab's map: draggable location nodes joined by their connections,
on a pannable, zoomable canvas.

```
LocationGraphWidget            toolbar, InteractiveViewer, layers
 ├── LocationGraphController   positions, edges, view transform (ChangeNotifier)
 │    └── tidyLayout()          one-shot force layout for "Tidy layout"
 ├── LocationInteractionHandler           taps, drags, zoom buttons
 ├── LocationNodeWidget        (../location_node_widget.dart)
 ├── LocationEdgePainter       (../location_edge_painter.dart)
 └── LocationGraphStyle        node size, canvas size, colours, initials
```

## How it fits together

- **Coordinates.** A location's saved `x`/`y` is the top-left corner of its
  node, in graph units with (0, 0) at the centre of a 2000×2000 canvas.
  `LocationGraphStyle` converts to canvas coordinates and gives the node size,
  so nodes and edges always agree.
- **Rebuilding.** `LocationGraphController` notifies when nodes move (dragging,
  tidying). Only the edges-and-nodes layer listens to it, inside its
  own `RepaintBoundary`. There are no timers.
- **Background.** The animated grid sits on its own layer and repaints itself
  through its painter's `repaint` listenable, without rebuilding widgets. It
  stops when hidden or when the platform asks for reduced motion. The rig's
  glow animates only the rig node, and only when the map has one.
- **Changes from outside.** The screen passes the game's (mutated) location
  list. The widget keeps a signature of ids and connections and rebuilds the
  graph when it changes, keeping the zoom and pan.
- **Saving.** Saved positions are never overwritten. Locations without one are
  placed on a circle and saved after the frame. Positions that move together
  are saved in one batch through `onLocationsMoved`.
- **Tidy layout.** `tidyLayout()` works out a Fruchterman–Reingold layout in
  one go (deterministic, scaled to fit the canvas). The controller glides the
  nodes there, saves once, and the widget offers Undo.
- **Selection vs. camera.** Tapping a node selects it (the screen shows
  `LocationDetailsPanel`); it never moves the view. The screen moves the view
  explicitly through `LocationGraphWidgetState.centerOn` / `fitTo`, via a
  GlobalKey. A second tap within 350 ms edits; this is detected by hand so
  single taps aren't delayed waiting for a possible double tap.
- **Connecting.** Long-press a node (or Connect in the panel), then tap a
  target. The screen fades invalid targets through `dimmedLocationIds`
  (non-adjacent segments, existing connections) and offers Undo.
- **Names.** Drawn under each node; hidden below 45 % zoom, rebuilt only when
  crossing that threshold.

