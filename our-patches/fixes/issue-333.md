# 333: move-to stops at the selection

Issue marctjones/racket#333. Branch `patch/333-move-to-selection`, one commit from 4ea6688. File: `gui-lib/framework/private/text-basic.rkt`.

## Problem

`move-to` limited the end of the text to move to `(get-end-position)`, which is the end of the selection, and not the end of the text. With the caret at 0 it moved nothing, without an error. `move/copy-to-edit` has the same fault, because it calls `move-to`.

## Patch

`(last-position)` instead.

## Tests, before and after

`gui-test/tests/gracket/move-to-selection.rkt`, new: 35 checks fail without the patch, all pass with it. It tries every selection in a short text, and moves within one editor. The framework's `text.rkt` gives the same result in both.

## Performance, before and after

Not measured. The amount of work is the same.

## Alternatives and tradeoffs

- None considered: the limit was plainly meant to be the end of the text.

**Tradeoff:** a program that worked around the fault by setting the selection first still works.

## Not tested

macOS and Windows.
