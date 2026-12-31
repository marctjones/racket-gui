# 297: Windows: an upward slider has the wrong value

Issue marctjones/racket#297. Branch `patch/297-upward-slider`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/slider.rkt`.

## Problem

A slider's positions on Windows grow downward, so an upward slider has to convert them. `set-value` didn't, and `get-value` was wrong unless the range started at 0.

## Patch

Both convert in the same way, and the number next to the slider is always the value.

## Tests, before and after

`gui-test/tests/gracket/upward-slider.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** a program that worked around the wrong value on Windows has to stop.

## Not tested

ARM64 machines with Windows.
