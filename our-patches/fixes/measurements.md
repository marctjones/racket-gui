# Measurements

Racket 9.4, unpatched and with all patches of `all-patches` at the time (140, 233 to 250, 267, 306, 310, 341, 361, 390 and 395). Each number is the median, with the lowest and highest. The unpatched code is measured twice, to show the noise. `our-patches/compare.rkt` makes these tables.

## Windows (x86_64), GitHub

| Measurement | Unpatched | Patched | Unpatched again |
| --- | --- | --- | --- |
| Pasteboard: insert one item | 2.99 µs (2.88 to 3.86) | 2.92 µs (2.81 to 3.08) | 2.95 µs (2.82 to 3.04) |
| Pasteboard: move one item | 1.91 µs (1.83 to 1.95) | 1.9 µs (1.82 to 3.55) | 1.88 µs (1.81 to 1.98) |
| Pasteboard: raise one item | 0.8 µs (0.75 to 0.82) | 0.81 µs (0.77 to 0.84) | 0.78 µs (0.75 to 0.87) |
| Pasteboard: first undo | 20.39 ms (19.23 to 23.03) | 0.06 ms (0.05 to 0.08) | 20.05 ms (19.21 to 21.1) |
| Text: 2000 undo steps | 11.6 ms (11.3 to 17.77) | 11.82 ms (11.44 to 12.25) | 11.31 ms (10.97 to 11.97) |
| Text: search 780,000 characters without case | 15.42 ms (14.36 to 15.89) | 15.46 ms (14.38 to 15.8) | 15.34 ms (14.96 to 34.46) |
| Text: search 780,000 characters with case | 12.34 ms (11.63 to 12.66) | 12.42 ms (11.67 to 13.14) | 12.13 ms (11.71 to 13.19) |
| Text: 2000 deletions at the end | 20.51 ms (19.81 to 20.77) | 19.9 ms (19.26 to 21.19) | 19.96 ms (19.39 to 20.45) |
| Pasteboard: save 5000 items | 47.15 ms (44.22 to 48.09) | 45.88 ms (43.88 to 47.62) | 46.5 ms (44.62 to 48.33) |
| Panels: 200 layouts of 100 panels | 469.52 ms (453.57 to 484.57) | 466.59 ms (450.38 to 492.24) | 467.67 ms (459.62 to 480.46) |

## Linux (x86_64) and macOS (ARM64)

These runs are still in progress.
