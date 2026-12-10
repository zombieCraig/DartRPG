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
