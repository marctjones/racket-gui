# 239: A locked pasteboard can be resized, and an empty deletion clears redo

Issue marctjones/racket#239. Branch `patch/239-locked-resize`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/pasteboard.rkt`.

## Problem

`resize` lacked the check for the lock that `move-to` has. `delete` with nothing selected recorded an empty undo step, which cleared the redo history.

## Patch

`resize` checks the lock. A deletion of nothing isn't recorded.

## Tests, before and after

`gui-test/tests/gracket/pasteboard-locked.rkt`, new: without the patch, the locked snip changes its size, and redo does nothing. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

No change beyond the noise between runs (see [the measurements](measurements.md)).

## Alternatives and tradeoffs

**Tradeoff:** a program that resizes snips in a locked pasteboard has to unlock it first, as it already must to move them.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
