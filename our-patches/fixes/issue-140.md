# 140: busy timers block a window

Issue #140. The patch is in the repository racket-gui, branch `claude/project-thread-f4zien`, commit c42ada4. File: `gui-lib/mred/private/wx/common/queue.rkt`.

## Problem

A window's events wait in queues with an order of rank: timers come before repainting, and repainting before mouse and keyboard. When two `timer%` objects together
need more time than their interval, one of them is always ready. Then nothing of lower rank is ever handled, and the window seems to hang until the timers stop.

## Patch

After each timer callback, waiting repaint events and then waiting input events get a turn before the next timer. A turn is one event, and more only while they start
within 10 ms. Otherwise the order is the same: a timer that is ready still goes before input that waits. The manual's section on event order says so now.

## Tests, before and after

| Test | Without | With |
|---|---|---|
| `gui-test/tests/gracket/busy-timers.rkt`, new, needs no display | 3 of 4 cases fail | all pass |
| 20 real mouse clicks while two timers work 20 ms every 16 ms, twice | 0 of 20 handled, 1 of 23 repaints | 20 of 20, and 22 of 22 |
| The same with no timer, one timer, and two timers that work 5 ms | 20 of 20 | 20 of 20 |
| `windowing.rktl`, `editor.rktl`, `paramz.rktl` and `wxme.rkt` of racket-gui | pass | pass |

`flush-stress.rkt` had not ended after 60 seconds in either version, so it says nothing.

## Performance, before and after

Linux x86_64, GTK 3 on a virtual display. Time to handle one empty event, median of 5 runs with the range, in microseconds.

| | Before | After |
|---|---|---|
| Input event | 1.43 (1.42 to 1.52) | 1.44 (1.43 to 1.52) |
| Timer | 1.74 (1.71 to 1.76) | 1.73 (1.72 to 1.75) |

No measurable cost.

## Alternatives and tradeoffs

- **One event of each kind after a timer, without the 10 ms.** Simpler, and tried first: it repainted everything and handled 8 of the 20 clicks in time, because a click is
  several events.
- **Handle events strictly in the order in which they came.** Fair, but a slow repaint would then delay timers that programs rely on.
- **Count a timer's next expiry from the end of all waiting work.** It changes when timers fire in programs that work well today.
- **Tradeoff:** a busy timer can fire later than before, by one repaint and one input event, or by up to 10 ms for each kind and the last event of each. Callbacks of low
  priority (`queue-callback` with `#f`) still wait as long as timers are busy.

## Not tested

macOS and Windows, which use the same queue.
