# 360: test:keystroke never sets shift, and picture buttons break button-push

Issue marctjones/racket#360. Branch `patch/360-test-keystroke`, one commit from 4ea6688. File: `gui-lib/framework/test.rkt`.

## Problem

- `test:keystroke` is documented to set shift for capital letters and some other characters. It searched for the list in itself, and never set it.
- `test:button-push` with a string or regexp failed when another button in the window had a bitmap label.
- `test:set-choice!` refused 0, the number of the first item.
- `test:set-choice!` and `test:set-list-box!` accept a regexp by contract, but then raised an exception.

## Patch

- It searches for the key.
- Labels that aren't strings don't match.
- The contract accepts 0.
- A regexp selects the first item that matches, as `test:set-radio-box!` does.

## Tests, before and after

`gui-test/tests/gracket/test-keystroke.rkt`, new: 10 checks fail without the patch, all pass with it.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- **Take the regexp out of the two contracts.** It would refuse a use that the documentation promises.

**Tradeoff:** a test that sends a capital letter now reaches key bindings with shift. Tests that worked around the fault with `'(shift)` still work.

## Not tested

macOS and Windows.
