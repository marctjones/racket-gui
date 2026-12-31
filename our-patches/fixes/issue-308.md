# 308: Windows: a dialog ignores the display's scale at first

Issue marctjones/racket#308. Branch `patch/308-dialog-scale`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/dialog.rkt`.

## Problem

The first size and position were used as pixels of the screen, so at 200% a dialog started at half its size.

## Patch

They are scaled, as for a frame.

## Tests, before and after

None. See "Not tested".

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: four numbers are multiplied when a dialog is made.

## Alternatives and tradeoffs

**Tradeoff:** a program that doubled the size for such displays gets a dialog that is too large.

## Not tested

The change itself: it needs a display with a scale other than 100%, which GitHub's machines don't have.
