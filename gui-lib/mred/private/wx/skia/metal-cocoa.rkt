#lang racket/base
;; macOS: GPU window surfaces on Metal (see gpu.rkt).
;;
;; One MTLDevice, command queue and Skia GrDirectContext per process, created on first
;; use in the main place (all Racket threads of a place run on one OS thread, which is
;; therefore the context's only user). The window's frame is a retained offscreen GPU
;; surface that the surface repaints in its dirty rectangles. Two ways to show it
;; (PLT_SKIA_METAL_PRESENT):
;;
;; * `iosurface` (the default): as the CPU path does, two IOSurfaces alternate as the
;;   view layer's contents, here as Metal textures (Skia render targets); a present
;;   copies, on the GPU, the dirty rectangles (and what the other surface missed) into the
;;   one not on screen, waits for the GPU, and sets it as the contents. Nothing blocks on
;;   the display, so there is no pacing, and input reaches the screen as soon as the CPU
;;   path's does.
;; * `drawable`: the view hosts a CAMetalLayer and a present copies the whole frame into its
;;   next drawable (drawables rotate, so each would need the dirty regions of the frames it
;;   missed). Measured slower to the screen for fast input: see pacing below.
;;
;; Frame pacing (drawable mode): Core Animation takes at most one drawable per display refresh, and when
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
         "../cocoa/types.rkt"
         "../../lock.rkt")

(provide (protect-out metal-context
                      metal-presenter%))

(define metal-lib (ffi-lib "/System/Library/Frameworks/Metal.framework/Metal" #:fail (lambda () #f)))
(void (ffi-lib "/System/Library/Frameworks/QuartzCore.framework/QuartzCore" #:fail (lambda () #f)))
(define MTLCreateSystemDefaultDevice
  (and metal-lib (get-ffi-obj "MTLCreateSystemDefaultDevice" metal-lib (_fun -> _id) (lambda () #f))))
(import-class CAMetalLayer)

(define MTLPixelFormatBGRA8Unorm 80)
(define trace? (and (getenv "PLT_SKIA_METAL_TRACE") #t))
(define present-mode (if (equal? (getenv "PLT_SKIA_METAL_PRESENT") "drawable") 'drawable 'iosurface))
(import-class MTLTextureDescriptor NSNumber NSDictionary NSArray)

;; IOSurfaces (as in host-cocoa.rkt's CPU path)
(define iosurface-lib (ffi-lib "/System/Library/Frameworks/IOSurface.framework/IOSurface" #:fail (lambda () #f)))
(define (ios-ffi name type) (and iosurface-lib (get-ffi-obj name iosurface-lib type (lambda () #f))))
(define IOSurfaceCreate (ios-ffi "IOSurfaceCreate" (_fun _pointer -> _pointer)))
(define IOSurfaceLock (ios-ffi "IOSurfaceLock" (_fun _pointer _uint32 _pointer -> _int)))
(define IOSurfaceUnlock (ios-ffi "IOSurfaceUnlock" (_fun _pointer _uint32 _pointer -> _int)))
(define IOSurfaceGetBaseAddress (ios-ffi "IOSurfaceGetBaseAddress" (_fun _pointer -> _pointer)))
(define IOSurfaceGetBytesPerRow (ios-ffi "IOSurfaceGetBytesPerRow" (_fun _pointer -> _size)))
(define-cf CFRelease (_fun _pointer -> _void))
(define (make-iosurface pw ph)
  (define (key n) (get-ffi-obj n iosurface-lib _pointer))
  (define (num n) (tell NSNumber numberWithLong: #:type _long n))
  (define keys (list (key "kIOSurfaceWidth") (key "kIOSurfaceHeight")
                     (key "kIOSurfaceBytesPerElement") (key "kIOSurfacePixelFormat")))
  (define vals (list (num pw) (num ph) (num 4) (num #x42475241))) ; 'BGRA'
  (with-autorelease
    (IOSurfaceCreate
     (tell NSDictionary dictionaryWithObjects: (tell NSArray arrayWithObjects: #:type (_list i _id) vals
                                                     count: #:type _NSUInteger 4)
           forKeys: (tell NSArray arrayWithObjects: #:type (_list i _pointer) keys
                          count: #:type _NSUInteger 4)))))
(define MTLTextureUsageShaderRead 1)
(define MTLTextureUsageRenderTarget 4)
;; -> (values id<MTLTexture> sk_surface) over the IOSurface, or (values #f #f)
(define (iosurface-render-target ctx surf pw ph)
  (define desc (tell MTLTextureDescriptor texture2DDescriptorWithPixelFormat: #:type _NSUInteger MTLPixelFormatBGRA8Unorm
                     width: #:type _NSUInteger pw height: #:type _NSUInteger ph
                     mipmapped: #:type _BOOL #f))
  (tellv desc setUsage: #:type _NSUInteger (bitwise-ior MTLTextureUsageShaderRead MTLTextureUsageRenderTarget))
  (define tex (tell device newTextureWithDescriptor: desc iosurface: #:type _pointer surf plane: #:type _NSUInteger 0))
  (define rt (and tex (wrap-metal-texture ctx tex pw ph)))
  (values tex rt))
(define (rect-union a b)
  (vector (min (vector-ref a 0) (vector-ref b 0)) (min (vector-ref a 1) (vector-ref b 1))
          (max (vector-ref a 2) (vector-ref b 2)) (max (vector-ref a 3) (vector-ref b 3))))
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
    (define/public (get-mode) present-mode)
    (define layer (and (eq? present-mode 'drawable) (tell CAMetalLayer layer)))
    (when layer
      (retain layer)
      (setup-metal-layer!))
    (define/private (setup-metal-layer!)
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
    (tellv view setLayer: layer))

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
      (if layer
          (max 0.0 (- next-present-at (current-inexact-monotonic-milliseconds)))
          0.0))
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
    (define/public (present bm live-resize? [rects #f])
      (if layer
          (present-drawable bm live-resize?)
          (present-iosurface bm rects)))

    ;; ------------------------------------------------------------ iosurface mode
    ;; two buffers: (vector iosurface texture sk-render-target pending-rect-or-#f)
    (define bufs #f)
    (define buf-w 0) (define buf-h 0)
    (define front 0)
    (define contents #f)
    (define/private (free-bufs!)
      (when bufs
        (for ([b (in-vector bufs)])
          (release-render-target (vector-ref b 2))
          (tellv (vector-ref b 1) release)
          (CFRelease (vector-ref b 0)))
        (set! bufs #f)))
    (define/private (present-iosurface bm rects)
      (define sc (send bm get-backing-scale))
      (define pw (inexact->exact (ceiling (* sc (send bm get-width)))))
      (define ph (inexact->exact (ceiling (* sc (send bm get-height)))))
      (define all (vector 0 0 pw ph))
      (define t0 (current-inexact-monotonic-milliseconds))
      (unless (and bufs (= buf-w pw) (= buf-h ph))
        (free-bufs!)
        (set! buf-w pw) (set! buf-h ph)
        (define bs (for/list ([i 2])
                     (define surf (make-iosurface pw ph))
                     (define-values (tex rt) (if surf (iosurface-render-target ctx surf pw ph) (values #f #f)))
                     (and rt (vector surf tex rt all))))
        (when (andmap values bs) (set! bufs (list->vector bs))))
      (cond
        [(not bufs)
         (set! failures (add1 failures))
         (when (= failures 1) (log-error "skia: no IOSurface render target for a window"))
         #f]
        [else
         (define dev-rects
           (if rects
               (for/list ([r (in-list rects)])
                 (vector (max 0 (inexact->exact (floor (* sc (vector-ref r 0)))))
                         (max 0 (inexact->exact (floor (* sc (vector-ref r 1)))))
                         (min pw (inexact->exact (ceiling (* sc (vector-ref r 2)))))
                         (min ph (inexact->exact (ceiling (* sc (vector-ref r 3)))))))
               (list all)))
         (define back-i (- 1 front))
         (define back (vector-ref bufs back-i))
         (define other (vector-ref bufs front))
         (define to-copy (if (vector-ref back 3) (cons (vector-ref back 3) dev-rects) dev-rects))
         (define canvas (render-target-canvas (vector-ref back 2)))
         (cond
           [(gpu-bitmap? bm) (copy-gpu-bitmap-rects! canvas bm to-copy)]
           [else (draw-cpu-bitmap! canvas bm pw ph)])
         (define t1 (current-inexact-monotonic-milliseconds))
         ;; Core Animation reads the IOSurface when it composites: the GPU must be done
         (gpu-flush! ctx #t)
         (define t2 (current-inexact-monotonic-milliseconds))
         (vector-set! back 3 #f)
         (vector-set! other 3 (for/fold ([u (vector-ref other 3)]) ([r (in-list dev-rects)])
                                (if u (rect-union u r) r)))
         (set! front back-i)
         (atomically
          (with-autorelease
            (define l (tell view layer))
            (when l
              (tellv l setContentsScale: #:type _CGFloat sc)
              (tellv l setContents: #:type _pointer (vector-ref back 0)))))
         (set! contents (vector-ref back 0))
         (define t3 (current-inexact-monotonic-milliseconds))
         (set! last-frame bm)
         (set! failures 0)
         (set! last-timing (vector (- t1 t0) (- t2 t1) (- t3 t2)))
         (when trace? (eprintf "metal present (iosurface): copy ~a GPU wait ~a contents ~a ms\n"
                               (/ (round (* 100 (- t1 t0))) 100.) (/ (round (* 100 (- t2 t1))) 100.)
                               (/ (round (* 100 (- t3 t2))) 100.)))
         #t]))
    ;; AppKit asks the view to update its layer (e.g. after it was hidden): show the contents again
    (define/public (refresh-layer)
      (when contents
        (define l (tell view layer))
        (when l (tellv l setContents: #:type _pointer contents))))

    ;; ------------------------------------------------------------ drawable mode
    (define/private (present-drawable bm live-resize?)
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

    ;; for tests: (list a r g b) at device pixel x, y of what is shown: the IOSurface on
    ;; screen (iosurface mode), or the last presented frame (drawable mode)
    (define/public (presented-argb-at x y)
      (cond
        [contents
         (IOSurfaceLock contents 1 #f) ; read-only
         (define p (IOSurfaceGetBaseAddress contents))
         (define off (+ (* y (IOSurfaceGetBytesPerRow contents)) (* 4 x)))
         (define bgra (for/list ([i 4]) (ptr-ref p _uint8 (+ off i))))
         (IOSurfaceUnlock contents 1 #f)
         (list (list-ref bgra 3) (list-ref bgra 2) (list-ref bgra 1) (list-ref bgra 0))]
        [else (presented-frame-argb-at x y)]))
    (define/private (presented-frame-argb-at x y)
      (and last-frame
           (let ([b (make-bytes 4)])
             (send last-frame get-argb-pixels x y 1 1 b #f #t #:unscaled? #t)
             (bytes->list b))))))
