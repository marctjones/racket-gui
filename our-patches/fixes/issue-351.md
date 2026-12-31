# 351: output without a flush appears at 2,000 characters a second

Issue marctjones/racket#351. Branch `patch/351-unflushed-output`, one commit from 4ea6688. File: `gui-lib/framework/private/text-port.rkt`.

## Problem

Output that isn't flushed waits for a timer, and each tick of 500 ms showed at most 1,000 bytes. DrRacket's interactions window uses these ports.

## Patch

A tick now shows everything that is waiting, still in pieces of 1,000 bytes. The cases for a flush already worked like this.

## Tests, before and after

`gui-test/tests/gracket/unflushed-output.rkt`, new: 4 checks fail without the patch, all pass with it. It includes characters of several bytes that don't fit evenly in the pieces. The framework's `text.rkt` gives the same result in both.

## Performance, before and after

Three runs under Xvfb. 20,000 bytes without a flush: 10,005 ms before, 516 to 518 ms after, which is one tick. With a flush: 13 to 14 ms before, 11 to 19 ms after. 500,000 bytes without a flush: not finished after 12 seconds before, 1,229 to 1,242 ms after. The longest time in which the window handled no events in that last run: 42 to 45 ms before, 42 to 44 ms after.

## Alternatives and tradeoffs

- **Larger pieces, one a tick.** Simple, but still slow for long output, and larger pieces block the window longer.

**Tradeoff:** the insertions of one tick are queued at once, so a very fast writer fills the queue of the window sooner than before.

## Not tested

macOS and Windows.
