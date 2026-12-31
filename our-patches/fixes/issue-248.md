# 248: Faults in list boxes, radio boxes and message boxes

Issue marctjones/racket#248. Branch `patch/248-list-and-message-box`, one commit from 4ea6688. Files: `gui-lib/mred/private/messagebox.rkt`, `gui-lib/mred/private/mritem.rkt`.

## Problem

`append` kept the caller's own string, so a later change to it changed the list. `get-item-plain-label` raised an internal error for a bitmap. An exception while a message box was built for another thread left that thread waiting forever. `message-box` accepted `#f` as a message and then failed inside.

## Patch

`append` copies the string. The other cases raise a clear error, in the thread that made the call.

## Tests, before and after

`gui-test/tests/gracket/list-and-message-box.rkt`, new: without the patch, 8 checks fail, among them a caller that waits forever. All checks pass with it, on Linux (x86_64) and Windows (x86_64). The macOS run is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per user action.

## Alternatives and tradeoffs

- **Return `#f` as the plain label of a bitmap.** The documentation promises a string.

**Tradeoff:** none found.

## Not tested

Intel Macs, Linux and Windows on ARM64, and Wayland.
