# 371: write-animated-gif ignores #:loop? and #:disposal

Issue marctjones/racket#371. Branch `patch/371-gif-options`, one commit from 4ea6688. File: `gui-lib/mrlib/gif.rkt`.

## Problem

Both options only worked with `#:one-at-a-time? #t`. Without it, the image always repeated and had no disposal setting.

## Patch

The other branch uses the options too.

## Tests, before and after

`gui-test/tests/gracket/gif-options.rkt`, new: 7 checks fail without the patch, all pass with it. It reads the bytes of files made with all 16 combinations.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** a program that passed the options without effect gets a different file now.

## Not tested

macOS and Windows.
