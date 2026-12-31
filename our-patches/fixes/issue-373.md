# 373: a hierarchical list has a deleted item selected

Issue marctjones/racket#373. Branch `patch/373-hierlist-selection`, one commit from 4ea6688. File: `gui-lib/mrlib/hierlist/hierlist-unit.rkt`.

## Problem

After a list was deleted, `get-selected` could still return an item inside it. A deleted item said that it was selected.

## Patch

Before an item is deleted, the list looks for it among the selected item and the lists around that one, and clears the selection completely when it is found.

## Tests, before and after

`gui-test/tests/gracket/hierlist-selection.rkt`, new: 3 checks fail without the patch, all pass with it.

## Performance, before and after

Not measured. The search takes as many steps as the lists are deep.

## Alternatives and tradeoffs

- **Select a neighbour of the deleted item.** File browsers do that, but it would call the program's selection method in the middle of a deletion.

**Tradeoff:** as before, `on-select` isn't called when a deletion clears the selection.

## Not tested

macOS and Windows.
