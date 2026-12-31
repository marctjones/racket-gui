# 395: `racket/gui/base` loads all of `racket` on Linux

Issue 395 of marctjones/racket. Branch `patch/395-small-base`. Files: `gui-lib/mred/private/panel-wob.rkt`, `gui-lib/mred/private/wx/gtk/gl-cairo.rkt`.

## Problem

`racket/gui/base` is the library for programs that want few dependencies. Two of its internal modules started with `#lang racket`, so it loaded everything that `racket` has: contracts, `match`, units and more.
Neither module uses any of that.

## Patch

Both start with `#lang racket/base` now. Nothing else had to change.

## Tests, before and after

| Test | Without | With |
|---|---|---|
| `gui-test/tests/gracket/base-dependencies.rkt` (new): `racket` is not loaded by `racket/gui/base` | fails | passes |

## Performance, before and after

Linux x86_64, Racket 9.4, on a virtual display, 5 runs each (`fixes/bench-gui-base-memory.rkt`).

| | Before | After |
|---|---|---|
| Heap after loading and two collections | 133.7 MB | 125.6 MB |
| Time to load, median (range) | 642 ms (612 to 794) | 676 ms (549 to 888) |

The memory is the same in every run. The machine was busy with other tests, so the times say only that there is no large difference.

## Alternatives and tradeoffs

- **Load `gl-cairo.rkt` only when a program uses OpenGL on Wayland.** It would save a little more on X11, and is a larger change.
- **Tradeoff:** a program that uses `racket/gui/base` and got a library loaded through it by accident, for example with `module-declared?`, no longer does. A program that says what it requires isn't affected.

## Not tested

macOS and Windows. `panel-wob.rkt` is used there too, so the gain should be similar if nothing else loads `racket`.
