# 310: Windows: an image on the clipboard with a wrong size is read past its end

Issue marctjones/racket#310. Branch `patch/310-windows-clipboard`, one commit from 4ea6688. Files: `gui-lib/mred/private/wx/win32/clipboard.rkt`, `gui-lib/mred/private/wx/win32/hbitmap.rkt`.

## Problem

Width and height come from another program, and were trusted. A header with a large size made Racket read memory outside of the data, and a negative height, which is allowed, raised an exception. An exception left the clipboard open, so no other program could use it until Racket ended.

## Patch

The size in the header is checked against that of the data, and the image is ignored if they don't fit. Images whose first line is at the top work. The clipboard is closed in every case. Text without an end mark is read up to the size of the data. A client that has no text for the clipboard is skipped.

## Tests, before and after

`gui-test/tests/gracket/windows-clipboard.rkt`, new: without the patch, an image with its first line at the top raises an exception, and others read past their end. All checks pass with it, on Windows (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Let Windows make the bitmap (`CF_BITMAP`).** It would do the checks, but loses transparency, and a comment in the code says that it didn't work with some programs.

**Tradeoff:** an image with a slightly wrong header, which happened to work, is now ignored.

## Not tested

Windows on ARM64.
