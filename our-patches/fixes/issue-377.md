# 377: faults in embedded-gui

Issues marctjones/racket#377 and marctjones/racket#449. Branch `patch/377-embedded-gui`, one commit from 4ea6688. Files: in `gui-lib/embedded-gui/private/`: `cue-text.rkt`, `fixed-width-label-snip.rkt`, `stretchable-editor-snip.rkt`; `gui-lib/mrlib/private/aligned-pasteboard/stretchable-editor-snip.rkt`; two pages of the manual.

## Problem

1. A copy of a `cue-text%` deleted what the user had typed when it got the focus.
2. Toggle buttons call `turn-on` when they change to off, and `turn-off` when they change to on. The manual said the reverse.
3. `stretchable-editor-snip%` read its margins in the wrong order.
4. A label from `fixed-width-label-snip` could be drawn but not saved.
5. A copy of such a label, also by copy and paste, was an empty snip.

## Patch

1. The copy knows whether the cue text is still there.
2. The manual describes what the code does.
3. The right order, in both copies of the file, and the bottom margin for the height, where the right one was used.
4. One registered snip class for all labels. It saves the label with its list of labels. The same list always gives the same class, so a loaded label is an instance of the program's own class.
5. The class has a `copy` method, which keeps the border, margins, insets and style. It needs point 4, because copying to the clipboard also saves the snip, so it isn't a branch of its own.

## Tests, before and after

`gui-test/tests/gracket/embedded-gui-copies.rkt`, new: 9 checks fail, then it stops without the patch, all pass with it. `gui-test/tests/gracket/label-copy.rkt`, new: 6 checks fail without the patch, all pass with it.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- **Point 2: change the code instead of the manual.** Then the names would fit. But the only program that uses these buttons in Racket's own repositories, `test-case-box.rkt`, is written for the way the code works, and others may be too.

**Tradeoff:** a class for labels is kept as long as the program runs, one for each different list.

## Not tested

macOS and Windows.
