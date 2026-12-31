# 349: keyboard commands call functions that don't exist

Issue marctjones/racket#349. Branch `patch/349-dead-commands`, one commit from 4ea6688. Files: `gui-lib/framework/private/keymap-global.rkt`, `gui-lib/framework/private/keymap.rkt`.

## Problem

- `c:x;r;v` was bound to a misspelled name.
- The commands "replace & search forward" and "replace & search backward" called a method `replace&search`, which no frame has.
- "exit" called methods of editors and frames that don't exist.
- The "Go to line" message named the last line on the screen, not the last line of the text. They differ when lines are wrapped.

## Patch

- The name is spelled right.
- "replace & search forward" calls `search-replace`, which replaces and goes to the next match.
- "exit" finds the frame through the editor's canvas and does the same as the menu item Quit.
- The message uses `last-paragraph`, like the check before it.

## Tests, before and after

`gui-test/tests/gracket/keyboard-commands.rkt`, new: 8 checks fail without the patch, all pass with it. The number in the message isn't tested. The framework's `keys.rkt` gives the same result in both.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- **Add a backward version of `search-replace`.** No key is bound to the command, and it never worked. It is removed instead.

**Tradeoff:** a user keybindings file that names "replace & search backward" now gets an error for an unknown function when the key is pressed. Before, the error came from the missing method.

## Not tested

macOS and Windows.
