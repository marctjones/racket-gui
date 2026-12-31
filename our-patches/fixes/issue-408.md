# 408: a key press near the top of a long, coloured file scans everything after it

Issue 408 of marctjones/racket. Branch `patch/408-editor-port-scan`. File: `gui-lib/mred/private/snipfile.rkt`.

## Problem

An editor that colours its text, such as `racket:text%` in DrRacket, opens a port on the text from the change to the end after every change, and usually reads only a few words from it.
`open-input-text-editor` first looked for anything but text, such as an image, in the whole region. Every coloured word is a separate piece ("snip") of the text, so a file of 20,000 lines
has hundreds of thousands of them to look at.

## Patch

The port is opened after a look at the first 4,096 characters only. It already read the text in blocks of that size; now it checks each block before it reads it. When a block has something else
than text, the rest is read through the code for mixed content, which existed before.

A region of less than 4,096 characters, or one that the caller says it will read completely, is still checked to its end.

The old code also had a call to a method that doesn't exist, `edit-edit-sequence`, in a branch that could not be reached. It is gone with the rewrite. `patch/250-editor-slips` corrects the same
line, so merging both gives a conflict there: keep this version.

## Tests, before and after

| Test | Without | With |
|---|---|---|
| `gui-test/tests/gracket/text-port.rkt` (new): opening a port on 40,000 words takes less than 3 times as long as on 1,000 | fails: 91 ms against 10 ms | passes |
| The same file: 60 random mixtures of text and images give the same characters and images, from any start to any end, with and without `#:lock-while-reading?`; a snip filter applies everywhere | passes | passes |

## Performance, before and after

Linux x86_64, Racket 9.4, on a virtual display, middle one of 3 runs, each the median of 25 keys or 7 reads (`fixes/bench-editor-port.rkt`). Other tests ran on the same machine.

| | Before | After |
|---|---|---|
| 20,000 lines: key near the top | 65 ms | 1.3 ms |
| 20,000 lines: key near the end | 0.15 ms | 0.15 ms |
| 1,000 lines: key near the top | 1.7 ms | 1.3 ms |
| 20,000 lines: read all through the port | 127 ms | 130 ms |
| 20,000 lines with an image in the middle: read all | 1,154 ms | 957 ms |

## Alternatives and tradeoffs

- **Count the pieces that are not text in `text%`.** The check would then take no time at all, but every place that adds, removes or replaces a piece must keep the count right. That is much more code to get wrong.
- **Change only the colorer.** Other users of the port would stay slow.
- **Tradeoff:** a text with an image far from the start is now read in two ways, one after the other, so there is one more switch to get right. The random tests cover it.

## Not tested

macOS and Windows. The file is the same on all systems.
