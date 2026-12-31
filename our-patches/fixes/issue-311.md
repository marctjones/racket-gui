# 311: macOS: renaming a menu renames the first one

Issue marctjones/racket#311. Branch `patch/311-rename-menu`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/cocoa/menu-bar.rkt`.

## Problem

The number of the menu was always 1.

## Patch

It is the number of the menu that was meant.

## Tests, before and after

`gui-test/tests/gracket/macos-rename-menu.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

Intel Macs.
