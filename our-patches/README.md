# Our own patches to racket/gui

Nothing here is sent to Racket's developers unless Marc says so.

| Branch | What it holds |
|---|---|
| `upstream-master` | A plain copy of the original. Every patch starts at commit 4ea6688 on it. |
| `patch/140-busy-timers` | One commit: timers and events while the program is busy ([write-up](fixes/issue-140.md)) |
| `patch/233-pasteboard-style-undo` | One commit: undo of a style change in a pasteboard fails and leaves the editor stuck |
| `patch/234-raise-front-snip` | One commit: `raise` at the front and `lower` at the back fail |
| `patch/267-declined-replace` | One commit: the common file dialog returns a file the user declined to replace |
| `patch/341-pasteboard-undo-steps` | One commit: a single undo removes everything inserted in a pasteboard |
| `patch-notes` | This folder: write-ups and scripts |
| `all-patches` | The notes and every `patch/` branch merged. `all-patches.sh` makes it anew, so nobody commits to it. |

To review a patch, compare its branch with `upstream-master`. The numbers are those of the issues in marctjones/racket.

`compare.rkt` runs the tests that the patches add, three older tests, and `measure.rkt`, on `upstream-master` and on `all-patches`, or on another commit, and prints both results. A new patch needs no change to it: it finds the tests that a patch adds to `gui-test/tests/gracket`.

On GitHub, `.github/workflows/our-patches.yml` runs it on Linux, macOS and Windows when `all-patches` is pushed, unless that was made with `SKIP_TESTS=1`.
