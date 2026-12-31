# 309: The X selection is a second clipboard on Windows and macOS

Issue marctjones/racket#309. Branch `patch/309-x-selection-clipboard`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/common/clipboard.rkt`.

## Problem

The code asked whether a function exists, not what it returns.

## Patch

It calls the function. Both names now mean the same object, as documented.

## Tests, before and after

`gui-test/tests/gracket/x-selection-clipboard.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
