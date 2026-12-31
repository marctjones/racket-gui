# 313: macOS: deleting an item from a list box selects another one

Issue marctjones/racket#313. Branch `patch/313-list-box-selection`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/cocoa/list-box.rkt`.

## Problem

The table remembers the numbers of the selected rows, not the items. The callback could also run, though the program made the change.

## Patch

The numbers are corrected after `delete`, and cleared after `set` and `clear`. The callback stays quiet.

## Tests, before and after

`gui-test/tests/gracket/list-box-selection.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

- **Remove the row with `removeRowsAtIndexes:`.** The table then keeps the selection itself, but it also animates the change.

**Tradeoff:** a program that relied on the next item being selected after a deletion has to select it.

## Not tested

Intel Macs.
