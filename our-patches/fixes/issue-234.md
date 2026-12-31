# 234: `raise` at the front and `lower` at the back fail

Issue marctjones/racket#234. Branch `patch/234-raise-front-snip`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/pasteboard.rkt`.

## Problem

With no snip in front of or behind the given one, both methods failed with an internal error.

## Patch

Both do nothing then.

## Tests, before and after

`gui-test/tests/gracket/pasteboard-order.rkt`, new: without the patch, `raise` of the front snip raises an exception. All checks pass with it, on Linux (x86_64), macOS (ARM64) and Windows (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

No change beyond the noise between runs (see [the measurements](measurements.md)).

## Alternatives and tradeoffs

- **Raise a clear error.** The documentation doesn't mention any restriction, and the result that was asked for is already there.

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
