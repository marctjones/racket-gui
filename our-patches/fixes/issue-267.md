# 267: The common file dialog returns a file the user declined to replace

Issue marctjones/racket#267. Branch `patch/267-declined-replace`, one commit from 4ea6688. File: `gui-lib/mred/private/path-dialog.rkt`.

## Problem

The dialog stored its result before it asked whether to replace an existing file, and before the guard ran. After "No", closing the dialog still returned the path, so the caller could overwrite the file.

## Patch

The result is stored after the question and the guard.

## Tests, before and after

`gui-test/tests/gracket/put-file-replace.rkt`, new: without the patch, the declined path is returned. All checks pass with it, on Linux (x86_64), macOS (ARM64) and Windows (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** none found. Only the dialog with the style `'common` has this fault. The dialogs of the operating system are not affected.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
