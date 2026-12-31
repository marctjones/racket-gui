# 314: macOS: positions are wrong while the active window is on another display

Issue marctjones/racket#314. Branch `patch/314-second-display`, one commit from 4ea6688. Files: `gui-lib/mred/private/wx/cocoa/dc.rkt`, `gui-lib/mred/private/wx/cocoa/frame.rkt`, `gui-lib/mred/private/wx/cocoa/procs.rkt`.

## Problem

Positions were measured from the display with the active window, not from the first one.

## Patch

The first display is used everywhere.

## Tests, before and after

None. See "Not tested".

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: a call to the system is replaced with another.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

The change itself: it needs two displays of different heights. With one display, the old and the new code mean the same.
