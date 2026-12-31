# 300: Windows: a label with several lines is too high

Issue marctjones/racket#300. Branch `patch/300-label-lines`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/window.rkt`.

## Problem

The label was split into lines, but the whole label was measured for each. With 5 lines it got the height of 25.

## Patch

Each line is measured by itself.

## Tests, before and after

`gui-test/tests/gracket/label-lines.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** windows with such labels get smaller.

## Not tested

ARM64 machines with Windows.
