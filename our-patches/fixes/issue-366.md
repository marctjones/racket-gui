# 366: details of the overview, first line, ASCII art and search

Issue marctjones/racket#366. Branch `patch/366-delegate-first-line-search`, one commit from 4ea6688. Files: `gui-lib/framework/private/text-delegate.rkt`, `gui-lib/framework/private/text-first-line.rkt`, `gui-lib/framework/private/text-ascii-art.rkt`, `gui-lib/framework/private/frame.rkt`.

## Problem

1. The snips in the overview couldn't be copied, because `copy` returned nothing.
2. The overview stayed unlocked after a style change.
3. A style change over several pieces gave all of them the style of the first in the overview.
4. With enlarging of ASCII art on, Return outside a box did nothing.
5. A click on the first line used an old scroll position.
6. A backward search from an embedded editor didn't wrap around.

## Patch

1. `copy` returns the copy, with its text and style.
2. The overview is locked again.
3. Each run of snips with the same style is changed by itself.
4. When the box didn't grow, Return is handled as usual.
5. The test for the admin was the wrong way round.
6. The search starts again at the end of the text that is searched.

## Tests, before and after

`gui-test/tests/gracket/delegate-first-line-search.rkt`, new: 4 checks fail and the test ends with an error, before it reaches points 4 to 6 without the patch, all pass with it. The framework's `text.rkt`, `search.rkt` give the same result in both. Points 4 and 6 were reproduced without the patch in the review.

## Performance, before and after

Three runs, with the overview on. 100 style changes of a word: 3.7 to 3.8 ms before, 3.8 to 3.9 ms after. One style change of 2,000 lines: 49 to 52 ms before, 51 to 54 ms after.

## Alternatives and tradeoffs

- **Change the style of each snip alone.** This was the first version. It took 82 to 91 ms for the 2,000 lines.

**Tradeoff:** a style change over many differently coloured pieces does more work in the overview, because it was wrong before.

## Not tested

macOS and Windows.
