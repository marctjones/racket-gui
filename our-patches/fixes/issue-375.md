# 375: a saved syntax browser loses keywords and other literals

Issue marctjones/racket#375. Branch `patch/375-saved-syntax`, one commit from 4ea6688. File: `gui-lib/mrlib/syntax-browser.rkt`.

## Problem

A snip of the syntax browser is saved as a list. Only syntax objects, pairs, symbols, characters, numbers, strings, booleans and `()` were handled. Everything else came back as a symbol such as `|unknown: ...|`.

## Patch

Keywords, byte strings and regular expressions are written like the other plain values. Vectors, boxes, hashes and prefab structs are written with their parts, so syntax objects inside them keep their positions.

## Tests, before and after

`gui-test/tests/gracket/saved-syntax.rkt`, new: 16 checks fail without the patch, all pass with it. mrlib's `syntax-browser.rkt` and the tests in the module give the same result in both.

## Performance, before and after

Not measured. Saving does the same work for each part.

## Alternatives and tradeoffs

- **Raise the version of the snip class.** An older Racket would then refuse the snip. Without that, it reads the snip and shows `unknown` for the new kinds, as before.

**Tradeoff:** a snip that was saved before the patch keeps its `unknown` symbols, because the values are not in the file. Values that have no written form, such as procedures and paths, still become symbols.

## Not tested

macOS and Windows.
