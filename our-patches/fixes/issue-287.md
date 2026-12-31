# 287: Linux: a button with an image shows "&" and hides "_"

Issue marctjones/racket#287. Branch `patch/287-button-label`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/button.rkt`.

## Problem

The label for a button with both an image and text wasn't converted for GTK.

## Patch

It is converted, like that of other buttons.

## Tests, before and after

`gui-test/tests/gracket/button-image-label.rkt`, new: without the patch, the labels of all buttons with images are wrong. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Wayland, and Linux on ARM64.
