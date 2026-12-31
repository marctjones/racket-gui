# 298: Windows: releasing a scrollbar past 32,767 jumps

Issue marctjones/racket#298. Branch `patch/298-scroll-thumb`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/canvas.rkt`.

## Problem

The message has only 16 bits of the position, and they were read as a signed number.

## Patch

The full position comes from the control, if its low 16 bits agree with the message.

## Tests, before and after

`gui-test/tests/gracket/windows-scroll-thumb.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

- **Always use the position from the control.** Another program can send this message with a position of its own. The control doesn't know about that.

**Tradeoff:** none found.

## Not tested

A real drag with the mouse. The test sends the message.
