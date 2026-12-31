# 307: Windows: mouse events never report Alt or Caps Lock

Issue marctjones/racket#307. Branch `patch/307-windows-modifiers`, one commit from 4ea6688. Files: `gui-lib/mred/private/wx/win32/key.rkt`, `gui-lib/mred/private/wx/win32/procs.rkt`, `gui-lib/mred/private/wx/win32/window.rkt`.

## Problem

Both were always `#f`. Key events reported whether the Caps Lock key was held, not whether Caps Lock was on. `get-current-mouse-state` ignored the right shift key.

## Patch

Mouse events report Alt as Meta, as key events and the documentation do. Caps Lock counts when it is on, in all three places.

## Tests, before and after

`gui-test/tests/gracket/windows-modifiers.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** `get-caps-down` in key events is true for as long as Caps Lock is on. A keymap for a key without Caps Lock is affected while it is on.

## Not tested

ARM64 machines with Windows.
