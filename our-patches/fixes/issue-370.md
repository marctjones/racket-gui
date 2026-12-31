# 370: graphs keep drawing removed edges

Issue marctjones/racket#370. Branch `patch/370-graph-edges`, one commit from 4ea6688. File: `gui-lib/mrlib/private/graph.rkt`.

## Problem

With `cache-arrow-drawing?`, the drawing of the edges was kept after an edge was removed, and after a change of labels, fonts or arrow heads. Also, `after-interactive-move` called the subclass's `on-interactive-move`.

## Patch

All of these empty the cache, as adding an edge already did. The `inner` call has the right name.

## Tests, before and after

`gui-test/tests/gracket/graph-edges.rkt`, new: 8 checks fail without the patch, all pass with it. It compares each drawing with one made without the cache.

## Performance, before and after

Not measured. The edges are drawn once more after each such change.

## Alternatives and tradeoffs

- **Also redraw the window after an edge is removed.** `add-links` doesn't do it either, and programs that make many changes prefer to do it once at the end.

**Tradeoff:** a subclass that did its work after a move in `on-interactive-move`, because that was called twice, has to use the right method.

## Not tested

macOS and Windows.
