# 345: dragable panels push a child out of the window

Issue marctjones/racket#345. Branch `patch/345-dragable-minimums`, one commit from 4ea6688. File: `gui-lib/framework/private/panel.rkt`.

## Problem

When two or more children needed their minimum size, only one of them was subtracted from the space for the others. The first child got too much, and the last one was placed outside the panel.

## Patch

The subtraction adds up.

## Tests, before and after

`gui-test/tests/gracket/dragable-minimums.rkt`, new: 12 checks fail without the patch, all pass with it. It tries horizontal and vertical panels with six sets of percentages and two sizes. The framework's `panel.rkt` gives the same result in both.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
