# 233: Undo of a style change in a pasteboard fails

Issue marctjones/racket#233. Branch `patch/233-pasteboard-style-undo`, one commit from 4ea6688. Files: `gui-lib/mred/private/wxme/editor.rkt`, `gui-lib/mred/private/wxme/undo.rkt`.

## Problem

The undo record passed the old style twice instead of the style and the snip, so undo always raised an exception. The exception also left the editor locked in the middle of the undo, so nothing could be edited any more.

## Patch

The record passes the snip. Undo mode and the edit sequence now end even when an undo step raises an exception.

## Tests, before and after

`gui-test/tests/gracket/pasteboard-style-undo.rkt`, new: without the patch, undo raises an exception. All checks pass with it, on Linux (x86_64), macOS (ARM64) and Windows (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

No change beyond the noise between runs (see [the measurements](measurements.md)).

## Alternatives and tradeoffs

- **Correct only the arguments.** That repairs this record, but any other exception, for example from a procedure added with `add-undo`, would still lock the editor.

**Tradeoff:** after an exception in an undo step, the editor can be used but the step may be half done. Before, it could not be used at all.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
