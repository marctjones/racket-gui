# 424: a file that is created by a save isn't watched

Issue marctjones/racket#424. Branch `patch/424-watch-new-file`, one commit from 4ea6688. File: `gui-lib/framework/private/editor-autoload.rkt`.

## Problem

With the preference for loading changed files on, an editor asked the system to watch its file before a save. A new file didn't exist by then, so the editor didn't notice changes from outside until the second save.

## Patch

When there was no watch before the save, the editor asks once more after it.

## Tests, before and after

`gui-test/tests/gracket/autoload-new-file.rkt`, new: 1 check fails, and the test then ends with an error without the patch, all pass with it. It changes the file from outside, after the first and after a second save.

## Performance, before and after

Not measured. One more request to the system after a save or a load of a file that isn't watched.

## Alternatives and tradeoffs

- **Always ask after the save.** Changes from outside between the save and the request would be missed for every file. Now only a new file has that gap.

**Tradeoff:** a change in the moment between the first save and the request isn't noticed.

## Not tested

macOS and Windows.
