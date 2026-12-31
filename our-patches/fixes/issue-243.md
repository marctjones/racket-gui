# 243: A carriage return at the very end of a file is dropped

Issue marctjones/racket#243. Branch `patch/243-last-carriage-return`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/text.rkt`.

## Problem

It was held back to see whether a newline follows, and then forgotten.

## Patch

At the end of the file it is inserted as a newline, like any other lone carriage return.

## Tests, before and after

`gui-test/tests/gracket/text-last-return.rkt`, new: without the patch, the text lacks its last line end. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
