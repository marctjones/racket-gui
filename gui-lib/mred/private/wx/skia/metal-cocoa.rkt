#lang racket/base
;; macOS: GPU window surfaces on Metal (see gpu.rkt).
;;
;; One MTLDevice, command queue and Skia GrDirectContext per process, created on first
;; use in the main place (all Racket threads of a place run on one OS thread, which is
;; therefore the context's only user). Each window's view hosts a CAMetalLayer; the
;; window's frame is a retained offscreen GPU surface that the surface repaints in its
;; dirty rectangles, and `present` copies it, on the GPU, into the layer's next drawable.
;; (The drawables rotate, so each would need the dirty regions of the frames it missed;
;; a full GPU copy of the frame is simpler and costs about nothing on the GPU.)
;;
;; Frame pacing: Core Animation takes at most one drawable per display refresh, and when
;; frames come faster (typing, scrolling) `nextDrawable` blocks until one is free, which
;; blocks the OS thread and so every Racket thread. Instead, frames are spaced at least one
;; refresh apart: the surface's rendering thread asks `present-delay` and sleeps (a Racket
;; `sleep`: other threads keep running) *before* rendering, so each frame has the latest
;; changes. What reaches the screen is unchanged: only one frame per refresh can.
(require ffi/unsafe
         ffi/unsafe/objc
         racket/class
         racket/draw
         racket/draw/unsafe/cairo
         (only-in racket/draw/private/local get-cairo-surface)
         "gpu.rkt"
         "../cocoa/utils.rkt"
         "../cocoa/types.rkt")

(provide (protect-out metal-context
                      metal-presenter%))

(define metal-lib (ffi-lib "/System/Library/Frameworks/Metal.framework/Metal" #:fail (lambda () #f)))
(void (ffi-lib "/System/Library/Frameworks/QuartzCore.framework/QuartzCore" #:fail (lambda () #f)))
(define MTLCreateSystemDefaultDevice
  (and metal-lib (get-ffi-obj "MTLCreateSystemDefaultDevice" metal-lib (_fun -> _id) (lambda () #f))))
(import-class CAMetalLayer)

(define MTLPixelFormatBGRA8Unorm 80)
(define trace? (and (getenv "PLT_SKIA_METAL_TRACE") #t))
(define check? (equal? (getenv "PLT_SKIA_METAL_CHECK") "1"))

(define device #f)
(define queue #f)
(define context 'unknown)

;; -> GrDirectContext, or #f when GPU surfaces are off or unavailable
(define (metal-context)
  (when (eq? context 'unknown)
    (set! context
          (and (gpu-requested?)
               MTLCreateSystemDefaultDevice
               CAMetalLayer
               (let ([dev (MTLCreateSystemDefaultDevice)])
                 (and dev
                      (let ([q (tell dev newCommandQueue)])
                        (and q
                             (let ([c (make-metal-context dev q)])
                               (and c
                                    (begin
                                      (set! device dev)
                                      (set! queue q)
                                      c))))))))))
  context)

(define metal-presenter%
  (class object%
    (init-field view)
    (super-new)

    (define ctx (metal-context))
    (define layer (tell CAMetalLayer layer))
    (retain layer)
    (tellv layer setDevice: device)
    (tellv layer setPixelFormat: #:type _NSUInteger MTLPixelFormatBGRA8Unorm)
    ;; PLT_SKIA_METAL_CHECK=1 (tests): readable drawables, see `last-drawable-argb`
    (tellv layer setFramebufferOnly: #:type _BOOL (not check?))
    (tellv layer setOpaque: #:type _BOOL #t)
    (tellv layer setMaximumDrawableCount: #:type _NSUInteger 3)
    ;; PLT_SKIA_METAL_VSYNC=1: present in step with the display (nextDrawable then blocks
    ;; whenever frames come faster than the display, e.g. while typing)
    (tellv layer setDisplaySyncEnabled: #:type _BOOL (and (getenv "PLT_SKIA_METAL_VSYNC") #t))
    ;; during a live resize, show the last frame unscaled at the top left until the next one
    (tellv layer setContentsGravity: #:type _NSString "topLeft")
    ;; a layer-hosting view: the caller then turns on wantsLayer
    (tellv view setLayer: layer)

    (define drawable-w 0)
    (define drawable-h 0)
    (define scale 0.0)
    (define with-transaction? #f)
    (define last-frame #f)
    (define failures 0)
    ;; per-present timing (ms), for the metrics
    (define last-timing #f)

    (define next-present-at 0.0)
    ;; ms to wait before rendering the next frame (see frame pacing above)
    (define/public (present-delay)
      (max 0.0 (- next-present-at (current-inexact-monotonic-milliseconds))))
    ;; ms per refresh of the window's screen (60 Hz, 120 Hz with ProMotion, ...)
    (define/private (refresh-interval)
      (define w (tell view window))
      (define sc (and w (tell w screen)))
      (define fps (if (and sc (tell #:type _BOOL sc respondsToSelector: #:type _SEL (selector maximumFramesPerSecond)))
                      (tell #:type _NSInteger sc maximumFramesPerSecond)
                      60))
      (/ 1000.0 (if (positive? fps) fps 60)))

    (define/public (get-context) ctx)
    ;; with PLT_SKIA_METAL_CHECK=1: (list a r g b) at the center of the last drawable, read
    ;; back from the drawable itself (what Core Animation shows), not from the frame
    (define last-drawable-argb #f)
    (define/public (get-last-drawable-argb) last-drawable-argb)
    (define/public (get-last-frame) last-frame)
    (define/public (get-last-timing) last-timing)

    ;; w, h in points -> a GPU bitmap, or #f (the caller falls back to a CPU bitmap)
    (define/public (make-frame-bitmap w h s)
      (make-gpu-bitmap ctx w h #:backing-scale s))

    ;; Shows `bm` (a GPU bitmap, or a CPU bitmap if a GPU one could not be made).
    ;; live-resize?: present in step with the window's resize (Core Animation transaction).
    ;; Returns #t if presented.
    (define/public (present bm live-resize?)
      (define s (send bm get-backing-scale))
      (define pw (inexact->exact (ceiling (* s (send bm get-width)))))
      (define ph (inexact->exact (ceiling (* s (send bm get-height)))))
      (define t0 (current-inexact-monotonic-milliseconds))
      (with-autorelease
        (unless (and (= pw drawable-w) (= ph drawable-h))
          (set! drawable-w pw) (set! drawable-h ph)
          (tellv layer setDrawableSize: #:type _NSSize (make-NSSize pw ph)))
        (unless (= s scale)
          (set! scale s)
          (tellv layer setContentsScale: #:type _CGFloat s))
        (unless (eq? with-transaction? live-resize?)
          (set! with-transaction? live-resize?)
          (tellv layer setPresentsWithTransaction: #:type _BOOL live-resize?))
        ;; blocks while all drawables are in flight (at most ~1 s, then #f)
        (define d (tell layer nextDrawable))
        (define t1 (current-inexact-monotonic-milliseconds))
        (define tex (and d (tell d texture)))
        (define rt (and tex (wrap-metal-texture ctx tex
                                                (tell #:type _NSUInteger tex width)
                                                (tell #:type _NSUInteger tex height))))
        (cond
          [rt
           (define canvas (render-target-canvas rt))
           (cond
             [(gpu-bitmap? bm) (draw-gpu-bitmap! canvas bm 0 0)]
             [else (draw-cpu-bitmap! canvas bm pw ph)])
           (when check? (set! last-drawable-argb (read-surface-argb rt (quotient pw 2) (quotient ph 2))))
           (define t2 (current-inexact-monotonic-milliseconds))
           ;; with a transaction, the drawable must be scheduled before `present`
           (gpu-flush! ctx (or live-resize? gpu-sync?))
           (release-render-target rt)
           (tellv d present)
           (define t3 (current-inexact-monotonic-milliseconds))
           (set! last-frame bm)
           (set! failures 0)
           ;; the next present one refresh after this one began
           (set! next-present-at (+ t0 (* 0.97 (refresh-interval))))
           (set! last-timing (vector (- t1 t0) (- t2 t1) (- t3 t2)))
           (when trace? (eprintf "metal present: nextDrawable ~a draw ~a flush+present ~a ms\n"
                                 (/ (round (* 100 (- t1 t0))) 100.) (/ (round (* 100 (- t2 t1))) 100.)
                                 (/ (round (* 100 (- t3 t2))) 100.)))
           #t]
          [else
           (set! failures (add1 failures))
           (when (= failures 1)
             (log-error "skia: no Metal drawable for a window (~a)" (if d "texture rejected" "timeout")))
           #f])))

    ;; a CPU frame (a GPU one could not be made): upload its pixels
    (define/private (draw-cpu-bitmap! canvas bm pw ph)
      (define cs (with-handlers ([exn:fail? (lambda (e) #f)]) (send bm get-cairo-surface)))
      (define data (and cs (begin (cairo_surface_flush cs) (cairo_image_surface_get_data* cs))))
      (cond
        [data (draw-raster-pixels! canvas data pw ph (cairo_image_surface_get_stride cs) 0 0)]
        [else
         (define b (make-bytes (* 4 pw ph)))
         (send bm get-argb-pixels 0 0 pw ph b #f #t #:unscaled? #t)
         ;; ARGB -> BGRA
         (for ([i (in-range 0 (bytes-length b) 4)])
           (define a (bytes-ref b i)) (define r (bytes-ref b (+ i 1)))
           (define g (bytes-ref b (+ i 2))) (define bl (bytes-ref b (+ i 3)))
           (bytes-set! b i bl) (bytes-set! b (+ i 1) g) (bytes-set! b (+ i 2) r) (bytes-set! b (+ i 3) a))
         (draw-raster-pixels! canvas b pw ph (* 4 pw) 0 0)]))

    ;; for tests: (list a r g b) at device pixel x, y of the last presented frame
    (define/public (presented-argb-at x y)
      (and last-frame
           (let ([b (make-bytes 4)])
             (send last-frame get-argb-pixels x y 1 1 b #f #t #:unscaled? #t)
             (bytes->list b))))))
