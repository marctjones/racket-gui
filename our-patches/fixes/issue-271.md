# 271: The font menu's "-1" makes text larger

Issue marctjones/racket#271. Branch `patch/271-font-menu`, one commit from 4ea6688. File: `gui-lib/mred/private/editor.rkt`.

## Problem

The change for "-1" was 1. The item for a quarter of the size was called "/5", like the one after it.

## Patch

The change is -1 and the label is "/4".

## Tests, before and after

`gui-test/tests/gracket/font-menu.rkt`, new: without the patch, "-1" gives a larger size, and two items have the same name. All checks pass with it, on Linux (x86_64). The macOS and Windows runs are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
