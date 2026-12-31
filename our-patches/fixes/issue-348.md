# 348: some keyboard commands leave the editor stuck

Issue marctjones/racket#348. Branch `patch/348-stuck-edit-sequence`, one commit from 4ea6688. Files: `gui-lib/framework/private/keymap-global.rkt`, `gui-lib/framework/private/unicode-ascii-art.rkt`.

## Problem

An exception between `begin-edit-sequence` and `end-edit-sequence` leaves the editor frozen. It happened in `transpose-chars` (Ctrl+T) after the only character of a text, which was lost too. It also happened when a text box was widened or heightened with the caret beside it, or when a line in the middle was too short. While fixing it, another fault turned up: `transpose-chars` replaced an image by the text ".".

## Patch

- `transpose-chars` rings the bell when there is only one character before the caret. It moves a copy of an image or another snip that isn't text.
- Widening does nothing when no part of the box is in the caret's column, and leaves lines alone that are too short. The edit sequence starts after the search for the box.

## Tests, before and after

`gui-test/tests/gracket/stuck-edit-sequence.rkt`, new: 164 checks fail without the patch, all pass with it. It runs 1,500 commands on randomly damaged boxes. The framework's `keys.rkt` and the tests in `unicode-ascii-art.rkt` give the same result in both.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- **`dynamic-wind` around the edits.** The editor wouldn't freeze, but the command would still fail halfway and leave half an edit.
- **Widen the last column when the caret is just after the right edge.** It may be what the user wants, but it would be a new feature.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
