# 361: The editor freezes when the spell checker ends

Issue marctjones/racket#361. Branch `patch/361-aspell-exit`, one commit from 4ea6688. File: `gui-lib/framework/private/aspell.rkt`.

## Problem

Writing to a spell checker that had ended raised an exception in the thread that talks to it. The thread ended, and the editor waited for its answer forever. A slow start, of more than 0.1 seconds, turned spell checking off.

## Patch

A failed write counts as the end of the program: the answer is "no mistakes". A spell checker that had worked before is started again for the next line. The start may take 2 seconds. With `ispell`, which has no list of dictionaries, choosing one no longer fails.

## Tests, before and after

`gui-test/tests/gracket/aspell-exit.rkt`, new: without the patch, 10 checks fail, among them an editor that waits forever. All checks pass with it, on Linux (x86_64). The macOS run with the corrected test is still to come.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

No change for a spell checker that works: the wait ends when the program answers.

## Alternatives and tradeoffs

- **Start it again in every case.** A program that ends at once would be started for every line of text.
- **Send the line that failed again.** If that line is what ends the spell checker, this would go on forever.

**Tradeoff:** a spell checker that never answers now takes 2 seconds at the first use, in place of 0.1. After a crash, one line isn't checked until it changes.

## Not tested

A real `aspell`: the test uses stand-ins that end or wait at chosen moments. Windows has none that the test can start.
