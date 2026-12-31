# 334: file handlers registered by extension are never used

Issue marctjones/racket#334. Branch `patch/334-extension-handlers`, one commit from 4ea6688. Files: `gui-lib/framework/private/handler.rkt`, `gui-lib/framework/private/frame.rkt`.

## Problem

`find-handler` looked at the extension only when the name was a string, but its contract allows only paths. So only handlers with a predicate worked. Also, `edit-file` used `#:start-pos` and `#:end-pos` only for a file that was already open, and the saved position of a recent file was never used.

## Patch

The extension is always computed, and converted from bytes to a string. After opening a file at a position, `edit-file` calls the frame's `make-visible`. That method did nothing in the framework's own frames, so `frame:editor-mixin` now sets the selection. A recent file opens at its saved position, unless it is already open or the saved position is 0.

## Tests, before and after

`gui-test/tests/gracket/file-handlers.rkt`, new: 7 checks fail without the patch, all pass with it. The framework's `group-test.rkt` gives the same result in both. `handler-test.rkt` does not end within 100 seconds in either version, so it says nothing.

## Performance, before and after

Not measured. The work happens once when a file is opened.

## Alternatives and tradeoffs

- **Leave the positions alone and only repair the extensions.** The arguments are documented, so a caller has to expect that they work.

**Tradeoff:** a recent file now opens where it was closed, in DrRacket too, if its frame supports it. A subclass that overrides `make-visible` gets one more call when a file is opened with a position.

## Not tested

macOS and Windows.
