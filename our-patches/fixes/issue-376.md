# 376: details of name-message%, tab-choice, cache-image-snip% and switchable-button%

Issue marctjones/racket#376. Branch `patch/376-name-message`, one commit from 4ea6688. Files: `gui-lib/mrlib/name-message.rkt`, `gui-lib/mrlib/tab-choice.rkt`, `gui-lib/mrlib/cache-image-snip.rkt`, `gui-lib/mrlib/switchable-button.rkt`.

## Problem

1. A click on `name-message%` failed when a folder had a name of more than 200 characters. A `&` in a name was lost.
2. Its text was measured with one font and drawn with another.
3. `single-mixin` in `tab-choice.rkt` swapped the horizontal and vertical stretching.
4. Data of a `cache-image-snip%` that couldn't be read raised an exception, where a placeholder was intended.
5. `switchable-button%` kept its old text in the floating label, and called the wrong super method when the window was activated.

## Patch

1. Each `&` is doubled, and long names are cut to fit 200 characters.
2. Both use the given font.
3. The names are in the right order.
4. The placeholder is made with the right arguments. Lists of a wrong length get it too.
5. `set-label` updates the floating label, and the super method is the right one.

## Tests, before and after

`gui-test/tests/gracket/name-message-and-others.rkt`, new: 16 checks fail without the patch, all pass with it. The super method isn't tested.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** the folder menu shows a shortened name for very long names. The folder that is chosen is still the right one.

## Not tested

macOS and Windows.
