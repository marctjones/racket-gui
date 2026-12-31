# 245: Searching without case misses words, and fails past the end

Issue marctjones/racket#245. Branch `patch/245-find-string-case`, one commit from 4ea6688. Files: `gui-doc/scribblings/gui/text-class.scrbl`, `gui-lib/mred/private/wxme/text.rkt`.

## Problem

The word was changed with `string-downcase` and the text with `char-downcase`, which disagree on the last sigma of a Greek word. A start or end past the last position raised an internal error in some cases.

## Patch

Both sides are folded one character at a time with `char-foldcase`. Positions are cut to the length of the text. The documentation now says what `find-newline` returns.

## Tests, before and after

`gui-test/tests/gracket/find-string-case.rkt`, new: without the patch, the Greek word isn't found, and positions past the end raise an exception. All checks pass with it, on Linux (x86_64), macOS (ARM64) and Windows (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

A search of 780,000 characters takes the same time, with and without case.

## Alternatives and tradeoffs

- **Fold the whole word with `string-foldcase`.** It turns "ß" into "ss", which is longer, so positions in the text would no longer fit.

**Tradeoff:** searching for "i" without case no longer finds "İ", the Turkish capital with a dot. "ß" still doesn't match "ss", as before.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
