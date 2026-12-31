# 352: details of text ports, search, overview and single panels

Issue marctjones/racket#352. Branch `patch/352-ports-search-overview`, one commit from 4ea6688. Files: `gui-lib/framework/private/text-port.rkt`, `gui-lib/framework/private/text-misc.rkt`, `gui-lib/framework/private/frame.rkt`, `gui-lib/framework/private/panel.rkt`.

## Problem

- Any output set `allow-edits` to `#f`.
- Vertical markup was inserted as text or as one snip, depending on the position of the caret.
- When an image snip in markup couldn't be read, an error hid the alternative text.
- `all-string-snips?` stayed `#f` after the only other snip was deleted.
- `set-delegated-text` with `#f`, `set-replace-visible?` before the search bar was opened, and `replace-all` with an empty search text raised exceptions. The last one left the text in an edit sequence.
- `panel:single-mixin` kept a deleted child as its active child, so a new child was hidden and the panel empty.

## Patch

Each is repaired where it goes wrong. `active-child` returns `#f` when the active child has been deleted, and the next child that is added becomes the active one.

## Tests, before and after

`gui-test/tests/gracket/ports-search-overview.rkt`, new: 11 checks fail without the patch, all pass with it. The image snip that can't be read isn't tested; that repair comes from reading the code. The framework's `text.rkt`, `search.rkt`, `panel.rkt` give the same result in both.

## Performance, before and after

Not measured. `active-child` now searches the list of children, which has a few elements.

## Alternatives and tradeoffs

- **Make another child active when the active one is deleted.** The panel can't know which one, and other code expects to choose.

**Tradeoff:** the class interface now has `active-child` return `#f` in a case where it returned a deleted child.

## Not tested

macOS and Windows.
