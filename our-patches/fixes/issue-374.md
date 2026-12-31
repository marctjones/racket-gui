# 374: an expandable snip and its arrow get out of step

Issue marctjones/racket#374. Branch `patch/374-expandable-snip`, one commit from 4ea6688. Files: `gui-lib/mrlib/expandable-snip.rkt`, `gui-lib/mrlib/arrow-toggle-snip.rkt`.

## Problem

`set-open-state` opened the snip but not its arrow, so the first click did nothing visible. A copy of a closed arrow was open. Drawing an arrow changed the smoothing of the drawing context.

## Patch

`set-open-state` sets the arrow too, without calling the program's callback, as before. The copy gets the state as a boolean. The smoothing is put back. Setting the state of an arrow that isn't on a screen raised an exception, which this change would have made common, so that is repaired as well.

## Tests, before and after

`gui-test/tests/gracket/expandable-snip.rkt`, new: 2 checks fail, and the test ends with an error without the patch, all pass with it.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
