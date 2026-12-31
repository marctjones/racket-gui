# 305: Windows: one copy is printed, whatever number was chosen

Issue marctjones/racket#305. Branch `patch/305-print-copies`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/printer-dc.rkt`.

## Problem

Windows leaves the copies to the program unless a flag says otherwise. The flag was missing, and the program made none.

## Patch

The flag is set, so the driver makes the copies.

## Tests, before and after

None. See "Not tested".

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: one flag more in a call that opens a dialog.

## Alternatives and tradeoffs

- **Send the pages several times.** It works with every driver, but the pages can't be collated or stapled by the printer, and it is more code.

**Tradeoff:** with a driver that can't make copies, the dialog no longer offers them.

## Not tested

The change itself: it needs a person at the print dialog and a printer. It is based on Microsoft's documentation of `PRINTDLG`.
