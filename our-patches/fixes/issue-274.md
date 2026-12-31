# 274: The color dialog raises an error while alpha isn't a number

Issue marctjones/racket#274. Branch `patch/274-color-dialog-alpha`, one commit from 4ea6688. File: `gui-lib/mred/private/moredialogs.rkt`.

## Problem

This is the dialog that Racket draws itself, on macOS and on Linux with an old GTK. While the field for alpha was empty or wrong, moving a slider or repainting the preview raised an error.

## Patch

The preview uses the last valid value. OK is still off meanwhile.

## Tests, before and after

`gui-test/tests/gracket/color-dialog-alpha.rkt`, new: without the patch, moving a slider raises errors (on macOS). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Use 1.0 in place of the last value.** The preview would jump while the user types.

**Tradeoff:** none found.

## Not tested

Linux with an old GTK.
