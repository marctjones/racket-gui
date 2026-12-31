# 304: Windows: small upward turns of the wheel count as downward

Issue marctjones/racket#304. Branch `patch/304-fraction-wheel`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/window.rkt`.

## Problem

With the wheel mode `'fraction`, a turn of less than a step was always reported as downward, with a negative amount for the ones that were.

## Patch

The sign decides the direction, and the amount is positive.

## Tests, before and after

`gui-test/tests/gracket/windows-fraction-wheel.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

A real touchpad. The test sends the messages.
