# 347: a user keybindings file can't be removed

Issue marctjones/racket#347. Branch `patch/347-user-keybindings`, one commit from 4ea6688. File: `gui-lib/framework/private/keymap.rkt`.

## Problem

`remove-user-keybindings-file` removed the file's keymap from the global keymap, but it is in the user's keymap. The bindings stayed until the program ended, and adding the file again added a second copy. `set-chained-keymaps` raised an arity error for a keymap that already had chained keymaps.

## Patch

The right keymap, and the missing argument.

## Tests, before and after

`gui-test/tests/gracket/user-keybindings-files.rkt`, new: 3 checks fail, and the last one ends the test without the patch, all pass with it. The framework's `keys.rkt` gives the same result in both.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
