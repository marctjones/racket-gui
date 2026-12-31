# 391: Wayland isn't recognized under another name

Issue marctjones/racket#391. Branch `patch/391-wayland-name`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/queue.rkt`.

## Problem

Racket looked for a display whose name starts with "wayland", but the name can be anything. With another one, X11 functions were called with Wayland windows.

## Patch

GDK is asked for the type of the display.

## Tests, before and after

`gui-test/tests/gracket/wayland-name.rkt`, new: without the patch, a window can't be drawn, with an error about X11. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not measured. One question at the start is replaced with another.

## Alternatives and tradeoffs

**Tradeoff:** none found.

## Not tested

A real desktop: only weston 13 without a screen.
