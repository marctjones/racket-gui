# 329: a file that can't be watched stops all loads and saves

Issue marctjones/racket#329. Branch `patch/329-autoload-watcher`, one commit from 4ea6688. File: `gui-lib/framework/private/editor-autoload.rkt`.

## Problem

One background thread watches all open files, and every load and save sends it a message and waits until it is read. `filesystem-change-evt` gives `#f` when a file can't be watched, because it was deleted or the system has no watches left. The thread used that `#f` as an event, raised an exception and ended. From then on every load and save waited forever.

## Patch

`monitor-a-file` stops watching when there is no event. The thread does the same when it can't renew the event of a changed file.

## Tests, before and after

`gui-test/tests/gracket/autoload-watcher.rkt`, new: saving another file never returns without the patch, all pass with it. The test also checks that a file is still followed afterwards. The framework's `autosave.rkt` gives the same result in both.

## Performance, before and after

Not measured. One more test of a value per load and save.

## Alternatives and tradeoffs

- **Send messages without waiting (`thread-send`).** Any future fault in the thread could then not stop the editor. It also changes the order in which a save and the watcher see each other, which the code relies on to ignore the editor's own saves. Not done.

**Tradeoff:** a file that couldn't be watched isn't watched again until its next load or save, as before.

## Not tested

macOS and Windows.
