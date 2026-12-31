# 341: A single undo removes everything inserted in a pasteboard

Issue marctjones/racket#341. Branch `patch/341-pasteboard-undo-steps`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/pasteboard.rkt`.

## Problem

Changes to a pasteboard end their edit sequence while it is locked for writing. The flag that joins a change to the one before it was never cleared then, so all changes became one step.

## Patch

The flag is cleared in that case too.

## Tests, before and after

`gui-test/tests/gracket/pasteboard-undo-steps.rkt`, new: without the patch, the first undo removes all snips. All checks pass with it, on Linux (x86_64), macOS (ARM64) and Windows (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

The first undo of 5000 insertions takes 0.05 ms in place of about 25 ms, because it now undoes one of them.

## Alternatives and tradeoffs

**Tradeoff:** a user has to undo several times to go back several steps. A program that wants one step can use an edit sequence.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
