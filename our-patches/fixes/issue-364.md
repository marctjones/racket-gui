# 364: start-splash hangs after an exception

Issue marctjones/racket#364. Branch `patch/364-splash-exception`, one commit from 4ea6688. File: `gui-lib/framework/splash.rkt`.

## Problem

The functions of the splash screen that return a value run in its own event thread, and the caller waits on a channel. After an exception, for example in the program's paint procedure, nothing was sent, and the program never started.

## Patch

The exception goes through the channel and is raised in the caller.

## Tests, before and after

`gui-test/tests/gracket/splash-exception.rkt`, new: `start-splash` hangs without the patch, all pass with it.

## Performance, before and after

Not relevant.

## Alternatives and tradeoffs

- **Print the error and go on without a splash screen.** A program would then start in spite of a faulty splash screen. But the caller could not find out, and these functions would need a made-up result.

**Tradeoff:** a program whose paint procedure fails now stops with that error, unless it handles it. Before, it never started.

## Not tested

macOS and Windows.
