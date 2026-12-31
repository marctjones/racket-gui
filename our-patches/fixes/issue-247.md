# 247: Automatic resizing of a message can't be turned off

Issue marctjones/racket#247. Branch `patch/247-auto-resize-off`, one commit from 4ea6688. File: `gui-lib/mred/private/mritem.rkt`.

## Problem

The setting was computed as `(and #t)`, without the argument.

## Patch

It is computed from the argument.

## Tests, before and after

`gui-test/tests/gracket/message-auto-resize.rkt`, new: without the patch, the setting stays on. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
