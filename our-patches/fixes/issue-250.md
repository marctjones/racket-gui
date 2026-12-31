# 250: Slips in rarely used paths of the editors

Issue marctjones/racket#250. Branch `patch/250-editor-slips`, one commit from 4ea6688. Files: `gui-lib/mred/private/snipfile.rkt`, `gui-lib/mred/private/wxme/editor-canvas.rkt`, `gui-lib/mred/private/wxme/mline.rkt`, `gui-lib/mred/private/wxme/pasteboard.rkt`, `gui-lib/mred/private/wxme/text.rkt`.

## Problem

Found by reading: a refresh up to `'display-end` failed or had no effect, a delayed scroll forgot its bias, printed pages drew into their margins, empty clickbacks stayed after a deletion without undo, repeated events while dragging had an old time, and two names were wrong.

## Patch

Each is corrected. The other points of the issue are still open.

## Tests, before and after

`gui-test/tests/gracket/editor-slips.rkt`, new: without the patch, 5 checks fail. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

No change beyond the noise between runs (see [the measurements](measurements.md)).

## Alternatives and tradeoffs

**Tradeoff:** printed pages after the first may look different, because the margins now stay empty.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
