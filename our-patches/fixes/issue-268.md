# 268: Tab panels drawn by Racket lose their selection

Issue marctjones/racket#268. Branch `patch/268-portable-tab-selection`, one commit from 4ea6688. Files: `gui-lib/mred/private/mrpanel.rkt`, `gui-lib/mred/private/wxtabcanvas.rkt`.

## Problem

This is the panel with `'no-border` and `'flat-portable`, and on Windows also with `'no-border` and `'can-close` or `'can-reorder`. No tab was selected at first. Deleting, replacing or dragging tabs left the number of the selected one as it was, which could be past the end. After a drag, the labels weren't in their new order when `on-reorder` was called.

## Patch

The selection follows its tab. When the selected tab is deleted, the next one is selected. A drag now goes through the same code as for a native panel.

## Tests, before and after

`gui-test/tests/gracket/tab-canvas-selection.rkt`, new: without the patch, 7 checks fail. All checks pass with it, on Linux (x86_64). The macOS and Windows runs are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Correct the number only when it is read.** The panel would still draw the wrong tab as selected.

**Tradeoff:** `on-reorder` is now called from the event queue, a moment after the drag, as for native panels. A program that corrected the selection itself still works, because it sets the same value.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
