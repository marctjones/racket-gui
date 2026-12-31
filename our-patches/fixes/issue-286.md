# 286: Linux: a radio box calls its callback twice for one click

Issue marctjones/racket#286. Branch `patch/286-radio-box-callback`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/radio-box.rkt`.

## Problem

GTK sends the signal for a click also for the button that is turned off.

## Patch

The signal counts only if its button is turned on.

## Tests, before and after

`gui-test/tests/gracket/radio-box-callback.rkt`, new: without the patch, the callback is called twice. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Use the signal `toggled`.** It isn't sent for a click on the selected button, for which the callback is called now.

**Tradeoff:** none found.

## Not tested

Wayland, and Linux on ARM64.
