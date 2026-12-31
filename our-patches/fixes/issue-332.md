# 332: highlighted ranges are wrong after a deletion

Issue marctjones/racket#332. Branch `patch/332-highlight-after-delete`, one commit from 4ea6688. File: `gui-lib/framework/private/text-basic.rkt`.

## Problem

A range made with `#:adjust-on-insert/delete? #t` should stay on its text. A deletion inside the range cut its beginning off, one over its end moved the end too far, and one that covered it left it where it was.

## Patch

Both ends are adjusted alone: a position before the deletion stays, a deleted one becomes the start of the deletion, and a later one moves back.

## Tests, before and after

`gui-test/tests/gracket/highlight-after-delete.rkt`, new: 470 of 832 checks fail without the patch, all pass with it. It compares every possible deletion in a text of 40 characters with a count of the characters that are left. The framework's `text.rkt` gives the same result in both.

## Performance, before and after

100 deletions in a text with 2,000 ranges, three runs: 10.1 to 10.3 ms before, 9.3 to 9.5 ms after.

## Alternatives and tradeoffs

- **Remove a range when all of its text is deleted.** An empty range is drawn one pixel wide, so a line stays visible. But programs keep a key or a position to remove the range themselves, and `'dot` ranges are always empty.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
