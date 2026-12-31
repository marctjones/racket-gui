# 273: Tab panels drawn by Racket: empty space at the end, and a "+" that reacts without a press

Issue marctjones/racket#273. Branch `patch/273-tab-bar-scroll`, one commit from 4ea6688. File: `gui-lib/mred/private/wxtabcanvas.rkt`.

## Problem

The scroll position was kept within its limits only when it changed, so it could be past the end after the panel grew or tabs were removed. The "+" button reacted when the mouse was released over it, wherever it was pressed.

## Patch

The position is checked again when the limits may have changed. The button needs both the press and the release. An error message names the right limit.

## Tests, before and after

`gui-test/tests/gracket/tab-canvas-mouse.rkt`, new: without the patch, 2 checks fail. All checks pass with it, on Linux (x86_64). The macOS and Windows runs are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
