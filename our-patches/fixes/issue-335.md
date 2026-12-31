# 335: saving a file calls the methods for loading

Issue marctjones/racket#335. Branch `patch/335-autoload-save-methods`, one commit from 4ea6688. File: `gui-lib/framework/private/editor-autoload.rkt`.

## Problem

In a class made from `editor:autoload-mixin`, a save called the subclass's `on-load-file` and `after-load-file`. Its `on-save-file` and `after-save-file` never ran.

## Patch

The right names in the two `inner` calls.

## Tests, before and after

`gui-test/tests/gracket/autoload-save-methods.rkt`, new: fails without the patch, all pass with it. The framework's `text.rkt` gives the same result in both.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** a subclass that did its work for a save in `on-load-file`, because only that one ran, now has to use the right method.

## Not tested

macOS and Windows.
