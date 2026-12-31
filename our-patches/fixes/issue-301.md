# 301: Windows and macOS: `center` with `'horizontal` also moves a window vertically

Issue marctjones/racket#301. Branch `patch/301-center-horizontal`, one commit from 4ea6688. Files: `gui-lib/mred/private/wx/cocoa/frame.rkt`, `gui-lib/mred/private/wx/win32/frame.rkt`.

## Problem

The vertical position was set to the horizontal one.

## Patch

It keeps its value.

## Tests, before and after

`gui-test/tests/gracket/center-horizontal.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
