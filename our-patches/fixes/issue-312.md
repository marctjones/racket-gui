# 312: macOS: bitmaps in labels and from the clipboard stay in memory

Issue marctjones/racket#312. Branch `patch/312-bitmap-memory`, one commit from 4ea6688. Files: `gui-lib/mred/private/wx/cocoa/clipboard.rkt`, `gui-lib/mred/private/wx/cocoa/image.rkt`.

## Problem

The image made from the pixels was never released, and it keeps the pixels: 4 bytes for each. The copy also left out the last byte.

## Patch

It is released once it has been drawn. So is the image that is read from the clipboard.

## Tests, before and after

`gui-test/tests/gracket/bitmap-label-memory.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

See the test: it counts the memory of the process for 100 changes of a label with 4 MB of pixels.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

The two smaller leaks in the file dialogs, which are not patched: the menu bar and the delegate made for each dialog.
