# 240: `write-header` of a snip class is never called

Issue marctjones/racket#240. Branch `patch/240-snip-class-header`, one commit from 4ea6688. Files: `gui-lib/mred/private/wxme/editor.rkt`, `gui-lib/mred/private/wxme/stream.rkt`.

## Problem

The flag that says a class has written its header starts as 0. The code took 0 for true, so no class ever wrote one, and data kept there was lost without an error.

## Patch

Only `#t` counts as written. A class that writes nothing in `write-header` leaves no trace in the file.

## Tests, before and after

`gui-test/tests/gracket/snip-class-header.rkt`, new: without the patch, the method is never called. All checks pass with it, on Linux (x86_64), macOS (ARM64) and Windows (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Saving 5000 items takes the same time.

## Alternatives and tradeoffs

- **Always write an entry for each class.** Simpler, but every saved file would change, also for classes without a header.
- **Change the start value to `#f`.** The value comes from snip-lib, another package, so a program with a different version of it would still have the fault.

**Tradeoff:** `write-header` is now called once for every class with snips in the file, so a class whose method has a mistake shows it for the first time. Files of a class that does write a header now contain it. An older Racket reads them, because reading always worked. Files without headers stay the same, byte for byte.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
