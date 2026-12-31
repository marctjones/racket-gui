# 350: the autocompletion menu is outside the visible text

Issue marctjones/racket#350. Branch `patch/350-autocomplete-position`, one commit from 4ea6688. File: `gui-lib/framework/private/text-autocomplete.rkt`.

## Problem

The place of the menu was chosen by comparing a position in the whole text with the height of the visible part. In a text that was scrolled down there never seemed to be room below the line, so the menu went above it. At the top of the window it couldn't be seen, although it took the arrow and Return keys.

## Patch

The comparison uses the edges of the visible part. The same holds for the horizontal position.

## Tests, before and after

`gui-test/tests/gracket/autocomplete-position.rkt`, new: 2 checks fail without the patch, all pass with it. It opens the menu near the top and the bottom of the window, with and without scrolling.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
