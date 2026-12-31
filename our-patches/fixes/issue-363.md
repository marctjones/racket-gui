# 363: the inline overview takes memory while it is off

Issue marctjones/racket#363. Branch `patch/363-inline-overview-memory`, one commit from 4ea6688. File: `gui-lib/framework/private/text-inline-overview.rkt`.

## Problem

Loading a file and changing a style made the two bitmaps of the overview, whether or not it was shown. They have one row of pixels for each line and are up to 200 pixels wide.

## Patch

Both places do nothing while the overview is off. Turning it on already makes the bitmaps.

## Tests, before and after

`gui-test/tests/gracket/inline-overview-memory.rkt`, new: 2 checks fail without the patch, all pass with it. The framework's `inline-overview.rkt` gives the same result in both.

## Performance, before and after

Five files of 20,000 lines with the overview off, three runs. More memory in use: 299 to 301 MB before, 180 to 185 MB after, about 24 MB less for each file. Loading them: 4.5 to 4.8 s before, 3.3 to 4.0 s after.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
