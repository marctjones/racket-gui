# 269: Changes to tabs between a drag and `on-reorder` go wrong

Issue marctjones/racket#269. Branch `patch/269-tabs-after-drag`, one commit from 4ea6688. File: `gui-lib/mred/private/mrpanel.rkt`.

## Problem

For a moment after a drag, the old numbers of the tabs stay in use. During that time `append` raised an error, `set-item-label` changed the wrong tab, and `delete` left the table of numbers as it was.

## Patch

All three use the table and keep it up to date.

## Tests, before and after

`gui-test/tests/gracket/tabs-after-drag.rkt`, new: without the patch, `append` raises an error. All checks pass with it, on Linux (x86_64). The macOS and Windows runs are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

**Tradeoff:** `on-reorder` still gets the order from right after the drag, also when a tab was added or deleted since.

## Not tested

A real drag of a native tab. The test calls the method that the drag calls.
