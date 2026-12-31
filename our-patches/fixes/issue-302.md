# 302: Windows: a dialog appears on the main monitor, not over its parent

Issue marctjones/racket#302. Branch `patch/302-center-second-monitor`, one commit from 4ea6688. File: `gui-lib/mred/private/wx/win32/frame.rkt`.

## Problem

The position was forced into the main monitor.

## Patch

It is kept inside the work area of the monitor that has the parent.

## Tests, before and after

`gui-test/tests/gracket/center-in-parent.rkt`, new. It passes with and without the patch on a machine with one monitor, so it doesn't show the fault. It checks that centering still works.

Racket's own editor tests (`wxme`, `undo`, `pasteboard`) pass with and without all patches.

## Performance, before and after

Not relevant: the changed code runs once per event or change.

## Alternatives and tradeoffs

**Tradeoff:** over a parent on the main monitor, a large dialog now avoids the taskbar.

## Not tested

A machine with two monitors, which the fault needs. The test checks each monitor there is, and GitHub's machines have one.
