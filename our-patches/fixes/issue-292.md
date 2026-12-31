# 292: Linux: the side buttons of a mouse act as the middle button

Issue marctjones/racket#292. Branch `patch/292-side-buttons`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/window.rkt`.

## Problem

Every button other than the first and the third counted as the middle one. "Back" and "forward" therefore pasted the X selection into an editor.

## Patch

Buttons after the third are ignored, because `mouse-event%` has no type for them.

## Tests, before and after

`gui-test/tests/gracket/side-buttons.rkt`, new: without the patch, a middle click is reported for the buttons 8 and 9. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Add types for more buttons.** That would be a new feature, on all systems and in the documentation.

**Tradeoff:** a program that used a side button as the middle one can't anymore.

## Not tested

A real mouse: the test calls the function that handles GTK's events.
