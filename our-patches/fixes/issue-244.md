# 244: An extra blank line at the end after a delete

Issue marctjones/racket#244. Branch `patch/244-extra-blank-line`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/text.rkt`.

## Problem

The last snip of a wrapped line has the flag for a new line. If the rest of the text behind it was deleted, the flag stayed, and was taken for a real newline: a blank line was shown and counted.

## Patch

The flag is cleared when the snip becomes the last one, unless the line break is a real one.

## Tests, before and after

`gui-test/tests/gracket/text-last-line.rkt`, new: without the patch, `last-paragraph` is 1 in place of 0. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

2000 deletions at the end take the same time.

## Alternatives and tradeoffs

- **Test for a real newline where the extra line is decided.** It would hide the line, but the snip would keep a flag that isn't true, and other code reads it too.

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
