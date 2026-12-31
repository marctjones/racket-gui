# 367: an image cropped twice is drawn without the inner crop

Issue marctjones/racket#367. Branch `patch/367-nested-crop`, one commit from 4ea6688. File: `gui-lib/mrlib/image-core.rkt`.

## Problem

To save time, the clipping for a crop was skipped when the crop around it had the same points. The points are relative to the place where the image is drawn, so equal points can mean different places. Then too much of the inner image was visible.

## Patch

The offset is remembered with the points, and the clipping is skipped only when both are equal.

## Tests, before and after

`gui-test/tests/gracket/nested-crop.rkt`, new: 11 checks fail without the patch, all pass with it. It compares both ways of drawing an image at 15 places. mrlib's `image-core.rkt` gives the same result in both.

## Performance, before and after

Drawing an image with 1,000 nested crops, median of 7, three runs. At the same place, where clipping is still skipped: 9.3 to 9.8 ms before, 9.0 to 9.4 ms after. Each moved by a pixel: 8.9 to 9.5 ms before, 22.3 to 24.1 ms after. Before, that second image was drawn wrong: the time after is the cost of the clipping it needs.

## Alternatives and tradeoffs

- **Never skip the clipping.** Simpler, but slower for the case that the shortcut was made for.

**Tradeoff:** images that were drawn wrong become slower, by about 14 microseconds for each crop.

## Not tested

macOS and Windows.
