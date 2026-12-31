# 368: any two bitmaps count as the same image

Issue marctjones/racket#368. Branch `patch/368-same-bitmap`, one commit from 4ea6688. File: `gui-lib/mrlib/image-core.rkt`.

## Problem

When the first argument of `definitely-same-image?` is a `bitmap%`, the function used the second argument in its place, and compared that with itself. `big-bang` in `2htdp/universe` uses the function to skip drawing when nothing changed.

## Patch

The first argument.

## Tests, before and after

`gui-test/tests/gracket/same-bitmap.rkt`, new: 3 checks fail without the patch, all pass with it. mrlib's `image-core.rkt` gives the same result in both.

## Performance, before and after

Not measured. A program that draws with bitmaps in `big-bang` now draws every new one, which is what it asks for.

## Alternatives and tradeoffs

- **Compare the pixels.** The name says "definitely", and `#f` is a correct answer for equal pictures. Comparing pixels takes longer than drawing.

**Tradeoff:** none known. That a `big-bang` program was affected is from reading, not from a run.

## Not tested

macOS and Windows.
