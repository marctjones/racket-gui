# 270: `set-inset` of an editor snip changes the margins

Issue marctjones/racket#270. Branch `patch/270-editor-snip-inset`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/editor-snip.rkt`.

## Problem

The code was a copy of that for `set-margin`.

## Patch

It sets the insets, and the snip gets its new size at once.

## Tests, before and after

`gui-test/tests/gracket/editor-snip-inset.rkt`, new: without the patch, the insets stay, and the margins change. All checks pass with it, on Linux (x86_64). The macOS and Windows runs are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** a program that called `set-inset` and was happy with the changed margins looks different now.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
