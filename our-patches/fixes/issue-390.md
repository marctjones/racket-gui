# 390: Wayland: an OpenGL canvas can end the program

Issue marctjones/racket#390. Branch `patch/390-gl-parent-surface`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/gl-context.rkt`.

## Problem

Creating the OpenGL context of a visible canvas committed the surface of the window. GDK manages that surface. If it was between two of its own commits, the process ended with an assertion failure in Cairo, which no handler can catch.

## Patch

GDK is asked to redraw the canvas, and does the commit itself.

## Tests, before and after

`gui-test/tests/gracket/wayland-gl.rkt`, new: without the patch, the process is aborted. With compiled code and weston 13, that happened in 12 of 12 runs, and in 0 of 11 with the patch. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not measured. A commit is replaced with a redraw that was going to happen anyway.

## Alternatives and tradeoffs

- **Leave the commit out.** The canvas would appear in its place only when something else in the window changes.

**Tradeoff:** the canvas appears with the next redraw of the window, not at once. In screenshots, its place and size are the same as before.

## Not tested

A real desktop: only weston 13, without a screen and in a window. GNOME and KDE use other compositors.
