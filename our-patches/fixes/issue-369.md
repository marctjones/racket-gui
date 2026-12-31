# 369: hash tables with images as keys take quadratic time

Issue marctjones/racket#369. Branch `patch/369-image-hash`, one commit from 4ea6688. File: `gui-lib/mrlib/image-core.rkt`.

## Problem

Every image had the hash code 42, so a hash table compared each new image with all the others. A comparison can draw both images.

## Patch

The hash code comes from the width and the height, rounded as `equal?` rounds them. Equal images still have equal hash codes.

## Tests, before and after

`gui-test/tests/gracket/image-hash.rkt`, new: 1 check fails, the one that counts different hash codes without the patch, all pass with it. mrlib's `image-core.rkt` gives the same result in both.

## Performance, before and after

Images as keys of a new hash table, three runs. 250 images of different sizes: 8.5 to 10.3 ms before, 0.05 to 0.08 ms after. 1,000: 141 to 208 ms before, 0.2 to 0.4 ms after. 200 images of the same size in different colors: 3.5 to 5.1 s before, 3.0 to 3.1 s after.

## Alternatives and tradeoffs

- **Include the shape.** Images that draw the same can be made of different shapes and are `equal?`, so their hash codes would differ.
- **Draw the image and hash the pixels.** It would help for images of the same size, but `equal?` can also be decided by the shape alone, and drawing isn't exact enough to promise the same pixels then.

**Tradeoff:** images of the same size still take quadratic time. The order in which a hash table gives its images changes.

## Not tested

macOS and Windows.
