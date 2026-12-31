# 303: Windows: three changes of a list box go wrong

Issue marctjones/racket#303. Branch `patch/303-list-box-changes`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/list-box.rkt`.

## Problem

`set` showed a hidden list box. `set-string` lost the selection of its row. `append-column` made the column too narrow for its label.

## Patch

`set` shows the list box only if it was shown, `set-string` selects the row again, and `append-column` adds the same space as the constructor.

## Tests, before and after

`gui-test/tests/gracket/list-box-changes.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

ARM64 machines with Windows.
