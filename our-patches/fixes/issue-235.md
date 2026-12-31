# 235: Pasted snips land at the back

Issue marctjones/racket#235. Branch `patch/235-paste-in-front`, one commit from 4ea6688. File: `gui-lib/mred/private/wxme/pasteboard.rkt`.

## Problem

Each pasted snip was inserted "before itself", which put it behind everything else. The code that selects and centers the pasted snips looks for them at the front, so it did nothing unless the pasteboard was empty.

## Patch

Pasted snips are inserted in front of the snip that was first before.

## Tests, before and after

`gui-test/tests/gracket/pasteboard-paste.rkt`, new: without the patch, the order, selection and position are wrong. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Look for the pasted snips at the back.** They would be selected and centered, but hidden behind other snips.

**Tradeoff:** a program that relied on pasted snips being at the back sees a different order.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
