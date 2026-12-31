# 237: A pasteboard doesn't update an item's size after a style change

Issue marctjones/racket#237. Branch `patch/237-snip-style-size`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/pasteboard.rkt`.

## Problem

`change-style` with a snip argument didn't mark the snip for a new size, unlike `change-style` for the selection. Clicks, handles and redraws used the old area.

## Patch

The same marks are set in both cases.

## Tests, before and after

`gui-test/tests/gracket/pasteboard-snip-style.rkt`, new: without the patch, the recorded size stays the same. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** the size is computed again, once, at the next use.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
