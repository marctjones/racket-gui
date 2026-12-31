# 336: changes that preference callbacks make to the callbacks are lost

Issue marctjones/racket#336. Branch `patch/336-preference-callbacks`, one commit from 4ea6688. File: `gui-lib/framework/preferences.rkt`.

## Problem

When a preference changed, `check-callbacks` went through the list of callbacks and then stored that list again. A callback that removed itself came back, and one that was added by a callback disappeared.

## Patch

The callbacks of a copy of the list are called. Then the callbacks that were garbage collected are dropped from the list as it is by then.

## Tests, before and after

`gui-test/tests/gracket/preference-callbacks.rkt`, new: 3 checks fail without the patch, all pass with it. The framework's `prefs.rkt` gives the same result in both.

## Performance, before and after

Not measured. The list is visited twice instead of once.

## Alternatives and tradeoffs

- **Also skip a callback that another callback has just removed.** It would need a lookup for each callback. Not done: it is called one last time, as before.

**Tradeoff:** a callback that is added during a change is called from the next change on, not for the present one.

## Not tested

macOS and Windows.
