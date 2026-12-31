# 289: Linux: the scroll position can be past the end of a new range

Issue marctjones/racket#289. Branch `patch/289-scroll-range`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/canvas.rkt`.

## Problem

GTK doesn't move the position when the range gets smaller.

## Patch

The position moves to the end of the range.

## Tests, before and after

`gui-test/tests/gracket/scroll-range.rkt`, new: without the patch, the position stays at 8 in a range of 3. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Wayland, and Linux on ARM64.
