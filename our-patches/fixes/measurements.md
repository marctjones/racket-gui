# Measurements

Racket 9.4, unpatched and with all patches of `all-patches` at the time (140, 233 to 250, 267, 306, 310, 341, 361, 390 and 395). Each number is the median of 9 runs, with the lowest and highest. The unpatched code is measured twice, to show the noise. `our-patches/compare.rkt` makes these tables. All runs were on GitHub's machines.

The patches make the first undo in a large pasteboard fast. 2000 undo steps in a text take 4 to 6% longer on Linux, less than 0.001 ms for each step. On macOS and Windows that is within the noise. Nothing else changes by more than the noise.

## Linux (x86_64)

| Measurement | Unpatched | Patched | Unpatched again |
|---|---|---|---|
| Pasteboard: insert one item | 6.46 µs (6.27 to 7.49) | 6.46 µs (6.36 to 6.83) | 6.46 µs (6.3 to 6.6) |
| Pasteboard: move one item | 4.07 µs (3.98 to 4.14) | 4.11 µs (4.03 to 4.21) | 4.05 µs (4.0 to 4.21) |
| Pasteboard: raise one item | 1.83 µs (1.81 to 1.87) | 1.88 µs (1.78 to 1.92) | 1.83 µs (1.8 to 1.9) |
| Pasteboard: first undo | 43.36 ms (41.45 to 44.46) | 0.07 ms (0.06 to 0.09) | 43.93 ms (41.92 to 45.61) |
| Text: 2000 undo steps | 27.42 ms (26.37 to 28.23) | 28.65 ms (27.91 to 29.47) | 27.08 ms (26.64 to 28.0) |
| Text: search 780,000 characters without case | 26.88 ms (26.15 to 27.31) | 27.19 ms (26.4 to 27.9) | 26.77 ms (26.18 to 27.42) |
| Text: search 780,000 characters with case | 21.61 ms (20.91 to 23.22) | 22.09 ms (21.62 to 22.51) | 21.39 ms (21.09 to 23.8) |
| Text: 2000 deletions at the end | 48.07 ms (46.9 to 48.74) | 48.58 ms (46.3 to 50.14) | 47.87 ms (45.94 to 50.51) |
| Pasteboard: save 5000 items | 95.6 ms (93.53 to 99.24) | 96.25 ms (94.35 to 97.08) | 95.95 ms (93.48 to 98.01) |
| Panels: 200 layouts of 100 panels | 208.78 ms (200.23 to 218.41) | 211.05 ms (208.12 to 218.55) | 211.45 ms (206.97 to 219.3) |

## macOS (ARM64)

| Measurement | Unpatched | Patched | Unpatched again |
|---|---|---|---|
| Pasteboard: insert one item | 4.48 µs (4.22 to 6.24) | 4.22 µs (3.73 to 7.48) | 4.31 µs (3.83 to 4.86) |
| Pasteboard: move one item | 2.91 µs (2.75 to 4.74) | 2.87 µs (2.57 to 3.11) | 2.91 µs (2.48 to 4.5) |
| Pasteboard: raise one item | 1.42 µs (1.25 to 2.23) | 1.5 µs (1.29 to 1.61) | 1.53 µs (1.28 to 2.49) |
| Pasteboard: first undo | 30.81 ms (27.51 to 81.46) | 0.05 ms (0.05 to 0.06) | 31.12 ms (28.86 to 43.27) |
| Text: 2000 undo steps | 17.79 ms (15.08 to 35.4) | 18.33 ms (16.07 to 19.76) | 18.12 ms (15.14 to 30.16) |
| Text: search 780,000 characters without case | 22.51 ms (19.35 to 30.02) | 22.13 ms (18.95 to 29.59) | 21.73 ms (20.37 to 22.62) |
| Text: search 780,000 characters with case | 16.6 ms (14.81 to 22.88) | 17.32 ms (16.73 to 21.93) | 16.97 ms (15.11 to 19.7) |
| Text: 2000 deletions at the end | 31.81 ms (26.31 to 40.78) | 31.6 ms (27.03 to 56.93) | 31.7 ms (26.76 to 33.13) |
| Pasteboard: save 5000 items | 62.65 ms (59.45 to 70.08) | 63.0 ms (58.62 to 93.73) | 63.0 ms (59.76 to 131.27) |
| Panels: 200 layouts of 100 panels | 1525.32 ms (1500.42 to 1775.9) | 1558.21 ms (1491.05 to 1727.5) | 1556.12 ms (1497.28 to 1873.91) |

## Windows (x86_64)

| Measurement | Unpatched | Patched | Unpatched again |
|---|---|---|---|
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
