# 306: Windows: a long suggested name is written past a buffer

Issue marctjones/racket#306. Branch `patch/306-windows-file-dialog`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/filedialog.rkt`.

## Problem

The buffer for the name has 4096 characters, and a longer suggested name was copied over its end, into other memory of the process. Choosing many files overflowed it on Windows' side, which looked like a cancelled dialog.

## Patch

A name that doesn't fit is left out, and so is one that Windows refuses. The buffer for several files has 524,288 characters. Errors that Windows reports are raised.

## Tests, before and after

`gui-test/tests/gracket/windows-file-dialog.rkt`, new: without the patch, 150 chosen files count as cancelled, and a long name fails. All checks pass with it, on Windows (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

The larger buffer is 1 MB, for the time that a dialog for several files is open.

## Alternatives and tradeoffs

- **Cut the name to fit.** Windows allows only 260 characters in most cases, so the dialog would refuse it anyway, and a cut name is misleading.
- **Make a larger buffer after the error and ask again.** The user would have to choose all files again.
- **Use the newer dialog of Windows (`IFileOpenDialog`).** It has no such buffer, but it means new code for every feature of the dialog.

**Tradeoff:** a program that suggests a name of more than 260 characters gets an empty name field and no message. An error that used to look like a cancelled dialog is now an exception.

## Not tested

Windows on ARM64.
