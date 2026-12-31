# 344: settings disturb an editor without a colorer

Issue marctjones/racket#344. Branch `patch/344-stopped-colorer`, one commit from 4ea6688. File: `gui-lib/framework/private/color.rkt`.

## Problem

An editor made with `color:text-mixin` doesn't have to run a colorer. Turning coloring off in the preferences still removed all styles of its text, turning it on again raised an exception, and so did each change of the spelling settings.

## Patch

While the colorer is stopped, these methods only store the new value. `start-colorer` reads all of them.

## Tests, before and after

`gui-test/tests/gracket/stopped-colorer.rkt`, new: 8 checks fail without the patch, all pass with it. It also checks that a running colorer still follows the preference. The framework's `color-text.rkt` and `racket.rkt` give the same result in both.

## Performance, before and after

Not relevant. The code that colors text did not change.

## Alternatives and tradeoffs

- **Let `_start-colorer` ignore a missing lexer.** The lost styles would need their own fix, and a real mistake in a program would go unnoticed.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
