# 330: autosave stops when its table of contents is damaged

Issue marctjones/racket#330. Branch `patch/330-autosave-toc`, one commit from 4ea6688. File: `gui-lib/framework/private/autosave.rkt`.

## Problem

The list of autosave files was written in place, so a crash or a full disk could leave it empty or cut off. Every later autosave then failed on reading it, in this session and in the next ones. Any error in an autosave also kept the timer from starting again, so autosaving ended silently. While fixing this, a third fault turned up: when another program holds the lock of the list, the code called its error handler with no argument, which raised an arity error.

## Patch

- The list is written to a temporary file that then replaces the old one.
- Unreadable content counts as an empty list. The check that the recovery window already had is now shared.
- The timer starts again after an error. The names that were saved are remembered only when writing the list worked, so the next autosave adds what is missing.
- A lock that can't be claimed raises a clear error, and the next autosave tries again.

## Tests, before and after

`gui-test/tests/gracket/autosave-toc.rkt`, new: fails on the empty list without the patch, all pass with it. It tries six kinds of damage and an autosave that always fails. The framework's `autosave.rkt` gives the same result in both.

## Performance, before and after

Finding a name for one autosave, with a list of 50 entries, median of 21, three runs: 0.56 to 0.63 ms before, 0.62 to 0.77 ms after. An autosave happens every few minutes.

## Alternatives and tradeoffs

- **Keep the message box for a lock that can't be claimed.** That was the intention, but it never appeared. A dialog from a timer interrupts typing, and the next try nearly always works.
- **Rename the damaged list instead of dropping it.** The entries of a cut-off list are lost now. Its autosave files stay on disk, but the recovery window doesn't offer them.

**Tradeoff:** if the preferences folder can't be written, an error appears on the error port at every autosave, not only at the first. If the list is a symbolic link, the link is replaced by a file.

## Not tested

macOS and Windows.
