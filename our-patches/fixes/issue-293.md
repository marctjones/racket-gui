# 293: Linux: a system font with a fractional size is ignored

Issue marctjones/racket#293. Branch `patch/293-fractional-font-size`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/procs.rkt`.

## Problem

The setting was read with a pattern for whole numbers. A font such as "Cantarell 10.5" was replaced with Sans at size 10.

## Patch

The pattern accepts a decimal part.

## Tests, before and after

`gui-test/tests/gracket/fractional-font-size.rkt`, new: without the patch, the font is Sans. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Round the size.** It would be slightly different from other programs. `font%` accepts fractional sizes.

**Tradeoff:** `(send normal-control-font get-size)` can be a number with a fraction.

## Not tested

Wayland, and Linux on ARM64.
