# 242: A clickback covers the wrong text after a deletion across its end

Issue marctjones/racket#242. Branch `patch/242-clickback-deletion`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/text.rkt`.

## Problem

A deletion that starts inside a clickback and ends after it left the end of the clickback as it was.

## Patch

The end moves to the start of the deletion.

## Tests, before and after

`gui-test/tests/gracket/clickback-delete.rkt`, new: without the patch, a character outside of the clickback reacts to clicks. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

No change beyond the noise between runs (see [the measurements](measurements.md)).

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
