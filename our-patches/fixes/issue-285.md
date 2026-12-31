# 285: Linux: a list box calls its callback for changes by the program

Issue marctjones/racket#285. Branch `patch/285-list-box-callback`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/gtk/list-box.rkt`.

## Problem

GTK reports a change of the selection also when the program causes it. `delete`, `clear`, `append-column` and `delete-column` passed that on. The last two also lost the selection.

## Patch

The report is ignored during these methods, as it was for others. After a change of the columns, the selection is set again.

## Tests, before and after

`gui-test/tests/gracket/list-box-callback.rkt`, new: without the patch, 8 checks fail. All checks pass with it, on Linux (x86_64).

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not measured. Each of these methods sets a flag more.

## Alternatives and tradeoffs

**Tradeoff:** a program on Linux that relied on the callback after `delete` doesn't get it anymore. On Windows it never did. macOS is issue 313.

## Not tested

Wayland, and Linux on ARM64.
