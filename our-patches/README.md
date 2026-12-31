# Our own patches to racket/gui

Nothing here is sent to Racket's developers unless Marc says so.

| Branch | What it holds |
|---|---|
| `upstream-master` | A plain copy of the original. Every patch starts at commit 4ea6688 on it. |
| `patch/140-busy-timers` | One commit: timers and events while the program is busy ([write-up](fixes/issue-140.md)) |
| `patch/233-pasteboard-style-undo` | One commit: undo of a style change in a pasteboard fails ([write-up](fixes/issue-233.md)) |
| `patch/234-raise-front-snip` | One commit: `raise` at the front and `lower` at the back fail ([write-up](fixes/issue-234.md)) |
| `patch/235-paste-in-front` | One commit: pasted snips land at the back ([write-up](fixes/issue-235.md)) |
| `patch/236-pasteboard-kill` | One commit: `kill` in a pasteboard adds to the clipboard ([write-up](fixes/issue-236.md)) |
| `patch/237-snip-style-size` | One commit: a pasteboard doesn't update an item's size after a style change ([write-up](fixes/issue-237.md)) |
| `patch/238-embedded-coordinates` | One commit: embedded items get wrong coordinates ([write-up](fixes/issue-238.md)) |
| `patch/239-locked-resize` | One commit: a locked pasteboard can be resized, and an empty deletion clears redo ([write-up](fixes/issue-239.md)) |
| `patch/240-snip-class-header` | One commit: `write-header` of a snip class is never called ([write-up](fixes/issue-240.md)) |
| `patch/241-padding-width` | One commit: padding wraps lines with the wrong sides ([write-up](fixes/issue-241.md)) |
| `patch/242-clickback-deletion` | One commit: a clickback covers the wrong text after a deletion across its end ([write-up](fixes/issue-242.md)) |
| `patch/243-last-carriage-return` | One commit: a carriage return at the very end of a file is dropped ([write-up](fixes/issue-243.md)) |
| `patch/244-extra-blank-line` | One commit: an extra blank line at the end after a delete ([write-up](fixes/issue-244.md)) |
| `patch/245-find-string-case` | One commit: searching without case misses words, and fails past the end ([write-up](fixes/issue-245.md)) |
| `patch/246-panel-border` | One commit: panels ignore their border for children that don't stretch ([write-up](fixes/issue-246.md)) |
| `patch/247-auto-resize-off` | One commit: automatic resizing of a message can't be turned off ([write-up](fixes/issue-247.md)) |
| `patch/248-list-and-message-box` | One commit: faults in list boxes, radio boxes and message boxes ([write-up](fixes/issue-248.md)) |
| `patch/249-cursor-update` | One commit: a new cursor isn't used until the mouse moves ([write-up](fixes/issue-249.md)) |
| `patch/250-editor-slips` | One commit: slips in rarely used paths of the editors ([write-up](fixes/issue-250.md)) |
| `patch/267-declined-replace` | One commit: the common file dialog returns a file the user declined to replace ([write-up](fixes/issue-267.md)) |
| `patch/268-portable-tab-selection` | One commit: tab panels drawn by Racket lose their selection ([write-up](fixes/issue-268.md)) |
| `patch/269-tabs-after-drag` | One commit: changes to tabs between a drag and `on-reorder` go wrong ([write-up](fixes/issue-269.md)) |
| `patch/270-editor-snip-inset` | One commit: `set-inset` of an editor snip changes the margins ([write-up](fixes/issue-270.md)) |
| `patch/271-font-menu` | One commit: the font menu's "-1" makes text larger ([write-up](fixes/issue-271.md)) |
| `patch/272-ps-setup-dialog` | One commit: the PostScript dialog drops settings and accepts negative numbers ([write-up](fixes/issue-272.md)) |
| `patch/273-tab-bar-scroll` | One commit: tab panels drawn by Racket: empty space at the end, and a "+" that reacts without a press ([write-up](fixes/issue-273.md)) |
| `patch/274-color-dialog-alpha` | One commit: the color dialog raises an error while alpha isn't a number ([write-up](fixes/issue-274.md)) |
| `patch/284-choice-delete` | One commit: Linux: a choice keeps the old count and loses its selection after a deletion ([write-up](fixes/issue-284.md)) |
| `patch/285-list-box-callback` | One commit: Linux: a list box calls its callback for changes by the program ([write-up](fixes/issue-285.md)) |
| `patch/286-radio-box-callback` | One commit: Linux: a radio box calls its callback twice for one click ([write-up](fixes/issue-286.md)) |
| `patch/287-button-label` | One commit: Linux: a button with an image shows "&" and hides "_" ([write-up](fixes/issue-287.md)) |
| `patch/288-x-selection-self` | One commit: Linux: a program can't read back its own X selection ([write-up](fixes/issue-288.md)) |
| `patch/289-scroll-range` | One commit: Linux: the scroll position can be past the end of a new range ([write-up](fixes/issue-289.md)) |
| `patch/291-alt-in-mouse-events` | One commit: Linux: Alt is Alt in mouse events and Meta in key events ([write-up](fixes/issue-291.md)) |
| `patch/292-side-buttons` | One commit: Linux: the side buttons of a mouse act as the middle button ([write-up](fixes/issue-292.md)) |
| `patch/293-fractional-font-size` | One commit: Linux: a system font with a fractional size is ignored ([write-up](fixes/issue-293.md)) |
| `patch/297-upward-slider` | One commit: Windows: an upward slider has the wrong value ([write-up](fixes/issue-297.md)) |
| `patch/298-scroll-thumb` | One commit: Windows: releasing a scrollbar past 32,767 jumps ([write-up](fixes/issue-298.md)) |
| `patch/299-scroll-limit` | One commit: Windows: scroll events past the end of the range ([write-up](fixes/issue-299.md)) |
| `patch/300-label-lines` | One commit: Windows: a label with several lines is too high ([write-up](fixes/issue-300.md)) |
| `patch/301-center-horizontal` | One commit: Windows and macOS: `center` with `'horizontal` also moves a window vertically ([write-up](fixes/issue-301.md)) |
| `patch/302-center-second-monitor` | One commit: Windows: a dialog appears on the main monitor, not over its parent ([write-up](fixes/issue-302.md)) |
| `patch/303-list-box-changes` | One commit: Windows: three changes of a list box go wrong ([write-up](fixes/issue-303.md)) |
| `patch/304-fraction-wheel` | One commit: Windows: small upward turns of the wheel count as downward ([write-up](fixes/issue-304.md)) |
| `patch/305-print-copies` | One commit: Windows: one copy is printed, whatever number was chosen ([write-up](fixes/issue-305.md)) |
| `patch/306-windows-file-dialog` | One commit: Windows: a long suggested name is written past a buffer ([write-up](fixes/issue-306.md)) |
| `patch/307-windows-modifiers` | One commit: Windows: mouse events never report Alt or Caps Lock ([write-up](fixes/issue-307.md)) |
| `patch/308-dialog-scale` | One commit: Windows: a dialog ignores the display's scale at first ([write-up](fixes/issue-308.md)) |
| `patch/309-x-selection-clipboard` | One commit: the X selection is a second clipboard on Windows and macOS ([write-up](fixes/issue-309.md)) |
| `patch/310-windows-clipboard` | One commit: Windows: an image on the clipboard with a wrong size is read past its end ([write-up](fixes/issue-310.md)) |
| `patch/311-rename-menu` | One commit: macOS: renaming a menu renames the first one ([write-up](fixes/issue-311.md)) |
| `patch/312-bitmap-memory` | One commit: macOS: bitmaps in labels and from the clipboard stay in memory ([write-up](fixes/issue-312.md)) |
| `patch/313-list-box-selection` | One commit: macOS: deleting an item from a list box selects another one ([write-up](fixes/issue-313.md)) |
| `patch/314-second-display` | One commit: macOS: positions are wrong while the active window is on another display ([write-up](fixes/issue-314.md)) |
| `patch/316-macos-slips` | One commit: macOS: several smaller faults ([write-up](fixes/issue-316.md)) |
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
| `patch/341-pasteboard-undo-steps` | One commit: a single undo removes everything inserted in a pasteboard ([write-up](fixes/issue-341.md)) |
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
| `patch/361-aspell-exit` | One commit: the editor freezes when the spell checker ends ([write-up](fixes/issue-361.md)) |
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
| `patch/390-gl-parent-surface` | One commit: Wayland: an OpenGL canvas can end the program ([write-up](fixes/issue-390.md)) |
| `patch/391-wayland-name` | One commit: Wayland isn't recognized under another name ([write-up](fixes/issue-391.md)) |
| `patch/395-small-base` | One commit: `racket/gui/base` loads all of `racket` on Linux ([write-up](fixes/issue-395.md)) |
| `patch/424-watch-new-file` | One commit: a file that is created by a save isn't watched ([write-up](fixes/issue-424.md)) |
| `patch-notes` | This folder: write-ups and scripts |
| `all-patches` | The notes and every `patch/` branch merged. `all-patches.sh` makes it anew, so nobody commits to it. Branches listed in `held.txt` are left out until the independent check has seen them. |

To review a patch, compare its branch with `upstream-master`. The numbers are those of the issues in marctjones/racket.

`compare.rkt` runs the tests that the patches add, three older tests, and `measure.rkt`, on `upstream-master` and on `all-patches`, or on another commit, and prints both results. A new patch needs no change to it: it finds the tests that a patch adds to `gui-test/tests/gracket`.

On GitHub, `.github/workflows/our-patches.yml` runs it on Linux, macOS and Windows when `all-patches` is pushed, unless that was made with `SKIP_TESTS=1`.
