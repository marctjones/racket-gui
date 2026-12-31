# 365: details of dialogs, menus and preferences

Issue marctjones/racket#365. Branch `patch/365-dialogs-menus-preferences`, one commit from 4ea6688. Files: `gui-lib/framework/gui-utils.rkt`, `gui-lib/framework/private/preferences.rkt`, `gui-lib/framework/private/menu.rkt`, `gui-lib/framework/private/color-prefs.rkt`.

## Problem

1. The two functions for a busy cursor accepted only whole seconds, although the default is a quarter. `local-busy-cursor` refused `#f` as the window.
2. `quote-literal-label` could cut a doubled `&` in two.
3. `show-tab-panel` found a nested panel only when its labels were given in reverse.
4. A menu without underscores lost a literal `&`.
5. "Don't notify again" for a locked preferences file had no effect.
6. `unsaved-warning` had a Save button when `can-save-now?` was `#f`.
7. A color preference forgot its smoothing when the program ended.

## Patch

1. The contracts accept any number from 0, and `#f` for the window.
2. The text is cut first, and cut further until it fits with every `&` doubled.
3. The order is the documented one.
4. The `&` is doubled again before the label is set.
5. The two results are taken in the right order.
6. No button, and no keyboard shortcut for it.
7. The smoothing is saved at the end of the list. Preferences from before still load, and older versions ignore the new element.

## Tests, before and after

`gui-test/tests/gracket/dialogs-menus-preferences.rkt`, new: 15 checks fail without the patch, all pass with it. Point 5 isn't tested; that repair comes from reading the code. The framework's `prefs.rkt`, `color-scheme.rkt` give the same result in both.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- **Accept both orders in `show-tab-panel`.** Two panels could then have the same path. DrRacket uses it with one label, so nothing changes there.

**Tradeoff:** a program that passed the labels in reverse has to turn them around. `unsaved-warning` without its optional arguments no longer offers to save, as documented.

## Not tested

macOS and Windows.
