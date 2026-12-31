# 238: Embedded items get wrong coordinates

Issue marctjones/racket#238. Branch `patch/238-embedded-coordinates`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/pasteboard.rkt`.

## Problem

`blink-caret` left out the box for x, so the x position landed in y. `on-char` passed the editor location and the mouse position where the display location and the editor location belong.

## Patch

Both compute the values that `on-event` already uses.

## Tests, before and after

`gui-test/tests/gracket/pasteboard-coordinates.rkt`, new: without the patch, a snip that records its arguments shows the wrong numbers. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** a snip class that corrected for the wrong numbers itself would now be wrong. That seems unlikely, because the same class in a `text%` always got the right ones.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
