# 372: in-terminal fails when output is cut inside a character

Issue marctjones/racket#372. Branch `patch/372-terminal-utf-8`, one commit from 4ea6688. File: `gui-lib/mrlib/terminal.rkt`.

## Problem

The output port of the window decoded each piece of output on its own. A character in two pieces raised an exception in the program that wrote it, and so did any byte that isn't UTF-8. `copy-port` cuts its output at 4,096 bytes, so copying a subprocess's output was enough.

## Patch

Bytes at the end that are the start of a character wait for the next piece. Other wrong bytes become `U+FFFD`. The decoding moved to the window's event thread, where pieces arrive one at a time and in order.

## Tests, before and after

`gui-test/tests/gracket/terminal-utf-8.rkt`, new: 7 checks fail without the patch, all pass with it.

## Performance, before and after

2,000 lines of 100 characters, three runs: 412 to 428 ms before, 410 to 429 ms after.

## Alternatives and tradeoffs

- **`reencode-output-port` around the port.** It does the same decoding, but buffers, so output would appear late without `flush-output`.
- **A converter from `bytes-open-converter`.** It holds memory outside of Racket that has to be closed.

**Tradeoff:** when a program ends in the middle of a character, its last bytes are not shown.

## Not tested

macOS and Windows.
