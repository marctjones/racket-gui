# 272: The PostScript dialog drops settings and accepts negative numbers

Issue marctjones/racket#272. Branch `patch/272-ps-setup-dialog`, one commit from 4ea6688. File: `gui-lib/mred/private/moredialogs.rkt`.

## Problem

The result was a new setup with only the fields of the dialog, so the file and the editor margin went back to their default values. A negative number was accepted, and then raised an error after the dialog had closed.

## Patch

The result starts as a copy of the given setup. OK is off while a field has a number that a setup can't have. The issue's third point, an unknown paper size, can't happen: a setup accepts only the four sizes that the dialog shows.

## Tests, before and after

`gui-test/tests/gracket/ps-setup-dialog.rkt`, new: without the patch, the editor margin and the file are lost, and OK stays on. All checks pass with it, on Linux (x86_64). The macOS and Windows runs are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** a program that relied on default values in the result gets those of the given setup.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
