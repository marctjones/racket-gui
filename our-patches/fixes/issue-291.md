# 291: Linux: Alt is Alt in mouse events and Meta in key events

Issue marctjones/racket#291. Branch `patch/291-alt-in-mouse-events`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/window.rkt`.

## Problem

The two kinds of event gave the same two modifiers opposite names.

## Patch

Mouse events now use the names of key events, which are the documented ones: "Meta (Unix)".

## Tests, before and after

`gui-test/tests/gracket/mouse-meta.rkt`, new: without the patch, a click with Alt reports Alt and not Meta. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

- **Change the key events.** Keymaps and menu shortcuts depend on them.

**Tradeoff:** a program on Linux that checks `get-alt-down` for a click has to check `get-meta-down`. `get-current-mouse-state` still says `'alt` for the Alt key, as on Windows.

## Not tested

A real mouse: the test calls the function that handles GTK's events.
