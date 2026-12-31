# 346: discrete-sizes panels ignore border and spacing

Issue marctjones/racket#346. Branch `patch/346-discrete-sizes-border`, one commit from 4ea6688. File: `gui-lib/framework/private/panel.rkt`.

## Problem

The minimum size used the spacing in place of the border. Children were placed without spacing, and aligned as if there was no border, so the last one could end outside the panel. A panel too small for its children raised an exception.

## Patch

All calculations subtract the borders and the spacing from the available size. When nothing fits, the smallest sizes are used. The sizes that a panel offers to a panel around it include its border and spacing.

## Tests, before and after

`gui-test/tests/gracket/discrete-sizes-border.rkt`, new: 14 checks fail without the patch, all pass with it. The framework's `panel.rkt` gives the same result in both.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- **Raise a clear error when nothing fits.** Other panels let their children stick out in that case, and the system can force a window to be smaller than its minimum.

**Tradeoff:** a panel with a border or a spacing looks different now, because they have an effect. Without them, the layout is the same.

## Not tested

macOS and Windows.
