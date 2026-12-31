# 288: Linux: a program can't read back its own X selection

Issue marctjones/racket#288. Branch `patch/288-x-selection-self`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/clipboard.rkt`.

## Problem

The program's client was asked for the X11 name of the type, such as `UTF8_STRING`, and not for the name that it had given, such as `TEXT`.

## Patch

It is asked for the name that it had given.

## Tests, before and after

`gui-test/tests/gracket/x-selection-self.rkt`, new: without the patch, the result is empty. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Wayland, and Linux on ARM64.
