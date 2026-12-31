# 337: load-file/gui-error asks for the file twice

Issue marctjones/racket#337. Branch `patch/337-load-file-prompt`, one commit from 4ea6688. File: `gui-lib/framework/private/editor-misc.rkt`.

## Problem

Without a file name, the method asked the user for a file, ignored the answer, and called `load-file` without a name, which asked again. After two times "Cancel" it returned `#t`, as if a file had been loaded.

## Patch

It loads the file that the user picked, and returns `#f` when there is none, as `save-file/gui-error` does.

## Tests, before and after

`gui-test/tests/gracket/load-file-prompt.rkt`, new: 4 checks fail without the patch, all pass with it. The framework's `load.rkt` did not end within 100 seconds in either version, so it says nothing.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- None considered.

**Tradeoff:** the empty string now also means "no name" for the load itself. Before, `load-file` was called with it.

## Not tested

macOS and Windows.
