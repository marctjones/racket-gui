# 236: `kill` in a pasteboard adds to the clipboard

Issue marctjones/racket#236. Branch `patch/236-pasteboard-kill`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/pasteboard.rkt`.

## Problem

The time was passed as the `extend?` argument of `cut`, and any number counts as true.

## Patch

The time is passed as the time.

## Tests, before and after

`gui-test/tests/gracket/pasteboard-kill.rkt`, new: without the patch, the clipboard holds both items. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** a program that used `kill` several times to collect items now gets only the last one, as documented. `cut` with `extend?` still collects.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
