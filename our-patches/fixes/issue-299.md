# 299: Windows: scroll events past the end of the range

Issue marctjones/racket#299. Branch `patch/299-scroll-limit`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/canvas.rkt`.

## Problem

The control's maximum includes the last page, and the code took it for the end of the range.

## Patch

The last position is worked out from the maximum and the page.

## Tests, before and after

`gui-test/tests/gracket/windows-scroll-limit.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** at the end of the range, another click on "down" sends no event anymore.

## Not tested

ARM64 machines with Windows.
