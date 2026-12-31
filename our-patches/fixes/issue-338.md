# 338: position, status line, callbacks and right-aligned text of frames

Issue marctjones/racket#338. Branch `patch/338-frame-details`, one commit from 4ea6688. Files: `gui-lib/framework/private/frame.rkt`, `gui-lib/framework/private/closest-monitor.rkt` (new), `gui-lib/framework/private/editor-misc.rkt`.

## Problem

- The position of a window on a monitor to the left of or above the main one was saved with a negative offset from the main monitor. The window then opened at (0, 0) the next time.
- A change of the status line from another eventspace ran in that eventspace, and not in the frame's.
- When the status line was hidden, a frame registered a callback for saving preferences twice and removed one. The other one kept the closed frame in memory.
- `editor:font-size-message%` drew right-aligned text outside the canvas.

## Patch

- The monitor that contains the point wins. The old search for the nearest corner is used only when no monitor contains it. The calculation is in a file of its own, so it can be tested without monitors.
- `do-main-thread` queues the work in the frame's eventspace.
- The callback is registered only when it isn't yet, and the registration is forgotten when it is removed.
- The width of the text is subtracted.

## Tests, before and after

`gui-test/tests/gracket/frame-details.rkt`, new: 12 checks fail without the patch, all pass with it. 9 of them are for the new function, which doesn't exist without the patch. The monitors in the test are made up: no run on a computer with two monitors was done. The framework's `frame.rkt` gives the same result in both.

## Performance, before and after

Not measured. The position is computed when a window has been moved.

## Alternatives and tradeoffs

- **Save positions relative to the whole desktop.** Simpler, but the saved preferences would change their meaning, and a window would be lost when a monitor is removed.

**Tradeoff:** none known.

## Not tested

macOS and Windows.
