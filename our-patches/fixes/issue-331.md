# 331: the old file gets a wrong name when an autosave is recovered

Issue marctjones/racket#331. Branch `patch/331-recovered-name`, one commit from 4ea6688. File: `gui-lib/framework/private/autosave.rkt`.

## Problem

Before an autosave replaces `foo.rkt`, the old file is renamed. The new name was `foo.rkt-autorec.foo` instead of `foo-autorec.rkt`, because the code took the wrong groups of a regular expression. When 100 such files existed, the old file was deleted.

## Patch

The right groups, without the extra dot. The search for a free name goes on past 100, so nothing is deleted.

## Tests, before and after

`gui-test/tests/gracket/recovered-name.rkt`, new: 4 of 5 checks fail without the patch, all pass with it. It presses the buttons of the real recovery window. The framework's `autosave.rkt` gives the same result in both.

## Performance, before and after

Not measured. This runs once when the user recovers a file.

## Alternatives and tradeoffs

- **Raise an error after 100 names.** The user would then have to clean up before the recovery works.

**Tradeoff:** a name that starts with its only dot, such as `.profile`, becomes `-autorec.profile`. That is what the original code meant to do.

## Not tested

macOS and Windows.
