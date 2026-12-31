# 316: macOS: several smaller faults

Issue marctjones/racket#316. Branch `patch/316-macos-slips`, one commit from 4ea6688. Files: `gui-lib/mred/private/wx/cocoa/canvas.rkt`, `gui-lib/mred/private/wx/cocoa/clipboard.rkt`, `gui-lib/mred/private/wx/cocoa/keycode.rkt`, `gui-lib/mred/private/wx/cocoa/list-box.rkt`, `gui-lib/mred/private/wx/cocoa/sound.rkt`, `gui-lib/mred/private/wx/cocoa/tab-panel.rkt`, `gui-lib/mred/private/wx/cocoa/window.rkt`.

## Problem

Green and blue were swapped when a canvas was cleared. The bitmap for "off" of `register-collecting-blit` was cut at the wrong place. A part of a composed text had the wrong end. Small turns of the wheel weren't reported at once with the mode `'fraction`. Shortcuts with Page Up and Page Down didn't work. A deleted column could be read. Clients of the clipboard never heard that they were replaced. `play-sound` failed for a missing file. Enabling a tab panel called a misspelled method.

## Patch

Each is corrected where it was.

## Tests, before and after

`gui-test/tests/gracket/macos-slips.rkt`, new: the runs on macOS and Windows are still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** a program sees more wheel events with the mode `'fraction`.

## Not tested

The colors, the bitmap for "off", composed text, the wheel and the tab panel. The test covers the clipboard, the sounds and the shortcuts.
