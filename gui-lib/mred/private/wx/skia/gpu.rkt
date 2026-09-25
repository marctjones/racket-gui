#lang racket/base
;; GPU window surfaces: whether to use them, and racket/draw's GPU surface API.
;;
;; With racket/draw on Skia, a host can back each top-level window with a Skia GPU
;; surface (Metal on macOS and iOS) instead of a CPU bitmap: the surface renders the view
;; tree into it (incrementally, as before) and the host blits it to the screen on the
;; GPU. bitmap% and everything that reads pixels stays on the CPU; reading a GPU frame
;; (tests, snapshots) is an explicit readback in racket/draw.
;;
;; Default: on for iOS, off for macOS. Measured on an M5 (racket-gui SKIA.md, racket-skia
;; bench-cross): on macOS GPU frames cost ~0.5-1 ms more per keystroke at p50, a worse
;; DrRacket keystroke p99 and ~190 MB more footprint, winning only on scrolling; on iOS
;; they are clearly better. PLT_SKIA_GPU=1 / =0 overrides either way. GPU frames are also
;; off with racket/draw's native (Cairo) backend, in the headless host (unless =1), and
;; when the GPU cannot be set up.
(require racket/lazy-require
         racket/draw/unsafe/skia-config)

(lazy-require [racket/draw/unsafe/skia-gpu
               (gpu-supported? make-metal-context make-gpu-bitmap gpu-bitmap? call-with-gpu-bitmap-clip
                               gpu-flush! gpu-context-abandoned? gpu-purge! gpu-cache-usage
                               gpu-readback-stats
                               wrap-metal-texture render-target-canvas release-render-target read-surface-argb
                               draw-gpu-bitmap! copy-gpu-bitmap-rects! draw-raster-pixels! clear-canvas! fill-canvas-rect!)])

(provide (protect-out gpu-requested?
                      gpu-sync?
                      gpu-supported? make-metal-context make-gpu-bitmap gpu-bitmap? call-with-gpu-bitmap-clip
                      gpu-flush! gpu-context-abandoned? gpu-purge! gpu-cache-usage
                      gpu-readback-stats
                      wrap-metal-texture render-target-canvas release-render-target read-surface-argb
                      draw-gpu-bitmap! copy-gpu-bitmap-rects! draw-raster-pixels! clear-canvas! fill-canvas-rect!))

;; Allowed by the environment and possible with this racket/draw?
(define (gpu-requested?)
  (define v (getenv "PLT_SKIA_GPU"))
  (and (cond [(member v '("0" "no" "off" "false")) #f]
             [v #t]
             [else (eq? (system-type 'os*) 'ios)])
       (eq? (draw-backend) 'skia)
       (with-handlers ([exn:fail? (lambda (e) #f)])
         (gpu-supported?))))

;; PLT_SKIA_GPU_SYNC=1: wait for the GPU to finish each frame before presenting it, so
;; that `present_ms` in the metrics includes the GPU's time (for measurements only).
(define gpu-sync? (and (getenv "PLT_SKIA_GPU_SYNC") #t))
