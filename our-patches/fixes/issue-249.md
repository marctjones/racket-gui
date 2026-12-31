# 249: A new cursor isn't used until the mouse moves

Issue marctjones/racket#249. Branch `patch/249-cursor-update`, one commit from 4ea6688. Files: `gui-lib/mred/private/wxme/editor-canvas.rkt`, `gui-lib/mred/private/wxme/private.rkt`.

## Problem

The timer for the update was never started. The code behind it had never run, and used a wrong name for a method and for a field.

## Patch

The timer is started, in the event thread of the canvas, and the names are right. Several changes in a row cause one update.

## Tests, before and after

`gui-test/tests/gracket/editor-cursor.rkt`, new: without the patch, the canvas doesn't ask for the new cursor. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Update at once, without a timer.** `set-cursor` may be called while the editor is locked for drawing or in the middle of an edit, when asking it for the cursor isn't safe.

**Tradeoff:** a program that sets a busy cursor and then works without a pause still shows it too late, because events have to be handled first.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
