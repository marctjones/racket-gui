# Our own patches to racket/gui

Nothing here is sent to Racket's developers unless Marc says so.

| Branch | What it holds |
|---|---|
| `upstream-master` | A plain copy of the original. Every patch starts at commit 4ea6688 on it. |
| `patch/140-busy-timers` | One commit: timers and events while the program is busy ([write-up](fixes/issue-140.md)) |
| `patch/233-pasteboard-style-undo` | One commit: undo of a style change in a pasteboard fails and leaves the editor stuck |
| `patch/234-raise-front-snip` | One commit: `raise` at the front and `lower` at the back fail |
| `patch/267-declined-replace` | One commit: the common file dialog returns a file the user declined to replace |
| `patch/329-autoload-watcher` | One commit: a file that can't be watched stops all loads and saves ([write-up](fixes/issue-329.md)) |
| `patch/330-autosave-toc` | One commit: autosave stops when its table of contents is damaged ([write-up](fixes/issue-330.md)) |
| `patch/331-recovered-name` | One commit: the old file gets a wrong name when an autosave is recovered ([write-up](fixes/issue-331.md)) |
| `patch/332-highlight-after-delete` | One commit: highlighted ranges are wrong after a deletion ([write-up](fixes/issue-332.md)) |
| `patch/333-move-to-selection` | One commit: move-to stops at the selection ([write-up](fixes/issue-333.md)) |
| `patch/334-extension-handlers` | One commit: file handlers registered by extension are never used ([write-up](fixes/issue-334.md)) |
| `patch/335-autoload-save-methods` | One commit: saving a file calls the methods for loading ([write-up](fixes/issue-335.md)) |
| `patch/336-preference-callbacks` | One commit: changes that preference callbacks make to the callbacks are lost ([write-up](fixes/issue-336.md)) |
| `patch/337-load-file-prompt` | One commit: load-file/gui-error asks for the file twice ([write-up](fixes/issue-337.md)) |
| `patch/338-frame-details` | One commit: position, status line, callbacks and right-aligned text of frames ([write-up](fixes/issue-338.md)) |
| `patch/341-pasteboard-undo-steps` | One commit: a single undo removes everything inserted in a pasteboard |
| `patch/344-stopped-colorer` | One commit: settings disturb an editor without a colorer ([write-up](fixes/issue-344.md)) |
| `patch/345-dragable-minimums` | One commit: dragable panels push a child out of the window ([write-up](fixes/issue-345.md)) |
| `patch/346-discrete-sizes-border` | One commit: discrete-sizes panels ignore border and spacing ([write-up](fixes/issue-346.md)) |
| `patch/347-user-keybindings` | One commit: a user keybindings file can't be removed ([write-up](fixes/issue-347.md)) |
| `patch/348-stuck-edit-sequence` | One commit: some keyboard commands leave the editor stuck ([write-up](fixes/issue-348.md)) |
| `patch/349-dead-commands` | One commit: keyboard commands call functions that don't exist ([write-up](fixes/issue-349.md)) |
| `patch/350-autocomplete-position` | One commit: the autocompletion menu is outside the visible text ([write-up](fixes/issue-350.md)) |
| `patch/351-unflushed-output` | One commit: output without a flush appears at 2,000 characters a second ([write-up](fixes/issue-351.md)) |
| `patch/352-ports-search-overview` | One commit: details of text ports, search, overview and single panels ([write-up](fixes/issue-352.md)) |
| `patch/360-test-keystroke` | One commit: test:keystroke never sets shift, and picture buttons break button-push ([write-up](fixes/issue-360.md)) |
| `patch/362-indent-guides-speed` | One commit: indent guides make every key press slower in a long file ([write-up](fixes/issue-362.md)) |
| `patch/363-inline-overview-memory` | One commit: the inline overview takes memory while it is off ([write-up](fixes/issue-363.md)) |
| `patch/364-splash-exception` | One commit: start-splash hangs after an exception ([write-up](fixes/issue-364.md)) |
| `patch/365-dialogs-menus-preferences` | One commit: details of dialogs, menus and preferences ([write-up](fixes/issue-365.md)) |
| `patch/366-delegate-first-line-search` | One commit: details of the overview, first line, ASCII art and search ([write-up](fixes/issue-366.md)) |
| `patch/367-nested-crop` | One commit: an image cropped twice is drawn without the inner crop ([write-up](fixes/issue-367.md)) |
| `patch/368-same-bitmap` | One commit: any two bitmaps count as the same image ([write-up](fixes/issue-368.md)) |
| `patch/369-image-hash` | One commit: hash tables with images as keys take quadratic time ([write-up](fixes/issue-369.md)) |
| `patch/370-graph-edges` | One commit: graphs keep drawing removed edges ([write-up](fixes/issue-370.md)) |
| `patch/371-gif-options` | One commit: write-animated-gif ignores #:loop? and #:disposal ([write-up](fixes/issue-371.md)) |
| `patch/372-terminal-utf-8` | One commit: in-terminal fails when output is cut inside a character ([write-up](fixes/issue-372.md)) |
| `patch/373-hierlist-selection` | One commit: a hierarchical list has a deleted item selected ([write-up](fixes/issue-373.md)) |
| `patch/374-expandable-snip` | One commit: an expandable snip and its arrow get out of step ([write-up](fixes/issue-374.md)) |
| `patch/375-saved-syntax` | One commit: a saved syntax browser loses keywords and other literals ([write-up](fixes/issue-375.md)) |
| `patch/376-name-message` | One commit: details of name-message%, tab-choice, cache-image-snip% and switchable-button% ([write-up](fixes/issue-376.md)) |
| `patch/377-embedded-gui` | One commit: faults in embedded-gui ([write-up](fixes/issue-377.md)) |
| `patch/395-small-base` | One commit: `racket/gui/base` loads all of `racket` on Linux ([write-up](fixes/issue-395.md)) |
| `patch/424-watch-new-file` | One commit: a file that is created by a save isn't watched ([write-up](fixes/issue-424.md)) |
| `patch-notes` | This folder: write-ups and scripts |
| `all-patches` | The notes and every `patch/` branch merged. `all-patches.sh` makes it anew, so nobody commits to it. |

To review a patch, compare its branch with `upstream-master`. The numbers are those of the issues in marctjones/racket.

`compare.rkt` runs the tests that the patches add, three older tests, and `measure.rkt`, on `upstream-master` and on `all-patches`, or on another commit, and prints both results. A new patch needs no change to it: it finds the tests that a patch adds to `gui-test/tests/gracket`.

On GitHub, `.github/workflows/our-patches.yml` runs it on Linux, macOS and Windows when `all-patches` is pushed, unless that was made with `SKIP_TESTS=1`.
