# 284: Linux: a choice keeps the old count and loses its selection after a deletion

Issue marctjones/racket#284. Branch `patch/284-choice-delete`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/choice.rkt`.

## Problem

`delete` never changed the count. GTK selects nothing after the selected item is removed, and nothing else was selected in its place. The callback was called, though the program made the change.

## Patch

The count goes down. If the selected item is deleted, the next one is selected, or the last one. The callback isn't called. This covers the part of issue 285 about `choice%`.

## Tests, before and after

`gui-test/tests/gracket/choice-delete.rkt`, new: without the patch, 8 checks fail. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Leave nothing selected.** That is allowed only for an empty choice, according to the documentation.

**Tradeoff:** macOS and Windows may select another item in this case. That was so before.

## Not tested

Wayland, and Linux on ARM64.
