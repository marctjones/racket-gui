# 241: Padding wraps lines with the wrong sides

Issue marctjones/racket#241. Branch `patch/241-padding-width`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/text.rkt`.

## Problem

The width for wrapping was computed with the top padding in place of the left or right one, and the left padding was counted twice.

## Patch

The width is that between the left and the right padding, in all places.

## Tests, before and after

`gui-test/tests/gracket/text-padding.rkt`, new: without the patch, the numbers of lines are wrong for each side. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

No change beyond the noise between runs (see [the measurements](measurements.md)).

## Alternatives and tradeoffs

**Tradeoff:** text in an editor with padding wraps at other places than before. Without padding nothing changes.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
