# 362: indent guides make every key press slower in a long file

Issue marctjones/racket#362. Branch `patch/362-indent-guides-speed`, one commit from 4ea6688. File: `gui-lib/framework/private/text-indent-guides.rkt`.

## Problem

The guides remember their horizontal positions. Every change of the text computed the positions for all lines of the file again.

## Patch

A change only marks the positions as out of date. Drawing computes them for the guides that it draws. The full calculation still exists for `get-guides`, which the tests use.

## Tests, before and after

`gui-test/tests/gracket/indent-guides-speed.rkt`, new: 1 check fails, the one that counts how often a position is computed without the patch, all pass with it. It also makes 200 random edits, some with a change of font size, and compares guides and drawing with those of a new editor with the same text. The framework's `text-indent-guides-test.rkt` gives the same result in both.

## Performance, before and after

Three runs under Xvfb, median time to insert one character:

| Lines | Before | After |
|---|---|---|
| 1,000 | 12.0 to 12.8 ms | 0.4 to 0.8 ms |
| 4,000 | 48.5 to 50.4 ms | 0.3 ms |
| 16,000 | 200 to 338 ms | 0.3 to 0.6 ms |

Inserting and then drawing the window, in the middle of a file with 16,000 lines: 200 to 207 ms before, 0.1 to 0.2 ms after.

## Alternatives and tradeoffs

- **Compute the positions for all lines later, when the program is idle.** The same work, spread out, and more state to keep right.

**Tradeoff:** each drawing computes the positions of the visible guides. That is included in the last measurement.

## Not tested

macOS and Windows.
