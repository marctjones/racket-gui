# 246: Panels ignore their border for children that don't stretch

Issue marctjones/racket#246. Branch `patch/246-panel-border`, one commit from 4ea6688. File: `gui-lib/mred/private/wxpanel.rkt`.

## Problem

`panel%` didn't add its border to the position of such a child. `horizontal-panel%` and `vertical-panel%` made the same mistake across their direction. The issue says that `vertical-panel%` was right. That was so only along its direction.

## Patch

The border is added in all three.

## Tests, before and after

`gui-test/tests/gracket/panel-border.rkt`, new: without the patch, children sit inside the border. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

200 layouts of 100 panels take the same time.

## Alternatives and tradeoffs

- **Correct `panel%` only.** It would change fewer programs, but leave the other two inconsistent with their documentation.

**Tradeoff:** **this changes how existing programs look.** In a panel with a border, children that don't stretch and aren't centered move by the width of the border. Of all patches here, this one is the most likely to surprise someone.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
