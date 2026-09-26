#lang racket/base
;; OpenGL canvases ('gl style, with-gl-context, swap-gl-buffers, get-gl-client-size) and
;; make-gl-bitmap on the skia platform (wx/skia/gl.rkt: an offscreen context whose
;; framebuffer is read back into the canvas at swap-gl-buffers). Drawing uses sgl; pixel
;; probes check colors, orientation, depth and stencil tests, resizing, animation, a
;; second canvas and a context used from another thread. Where the platform has no desktop OpenGL (iOS, Android, or no
;; GL driver), checks that `get-gl-context` is #f and that the reason is known.
(require "harness.rkt"
         racket/class
         racket/gui/base
         rackunit)

(define gl-supported? (dynamic-require 'mred/private/wx/skia/gl 'gl-supported?))
(define gl-unavailable-reason (dynamic-require 'mred/private/wx/skia/gl 'gl-unavailable-reason))
(define provider ((dynamic-require 'mred/private/wx/skia/gl 'gl-provider)))

(define (make-config #:ms [ms 4] #:stencil [stencil 1])
  (define c (new gl-config%))
  (send c set-multisample-size ms)
  (send c set-stencil-size stencil)
  (send c set-hires-mode #t)
  c)

(cond
  [(not (gl-supported?))
   (printf "gl-test: OpenGL not available here: ~a\n" (gl-unavailable-reason))
   (check-true (string? (gl-unavailable-reason)))
   (define f (new frame% [label "GL none"] [width 200] [height 200]))
   (define c (new canvas% [parent f] [style '(gl no-autoclear)]))
   (send f show #t)
   (check-false (send (send c get-dc) get-gl-context))
   (check-exn exn:fail? (lambda () (send c with-gl-context void)))
   (check-exn exn:fail:unsupported? (lambda () (make-gl-bitmap 10 10 (new gl-config%))))
   (send f show #f)]
  [else
   (define sgl (lambda (name) (dynamic-require 'sgl name)))
   (define-syntax-rule (define-sgl id ...) (begin (define id (sgl 'id)) ...))
   (define-sgl gl-viewport gl-matrix-mode gl-load-identity gl-ortho gl-clear-color gl-clear
     gl-begin gl-end gl-color gl-vertex gl-enable gl-disable gl-stencil-func gl-stencil-op
     gl-depth-func gl-color-mask gl-rotate gl-push-matrix gl-pop-matrix gl-flush
     gl-get-string)

   (define (rect x0 y0 x1 y1 [z 0.0])
     (gl-begin 'quads)
     (gl-vertex x0 y0 z) (gl-vertex x1 y0 z) (gl-vertex x1 y1 z) (gl-vertex x0 y1 z)
     (gl-end))

   ;; the scene, in GL coordinates 0..1 with y up:
   ;;  blue background; red left half; yellow strip at the top (checks the row order);
   ;;  a green square drawn with the stencil test only where a stencil rectangle was
   ;;  written (lower right); a far magenta square behind a near white one (depth test)
   (define frames 0)
   (define angle 0)
   (define (draw-scene glw glh)
     (gl-viewport 0 0 glw glh)
     (gl-matrix-mode 'projection)
     (gl-load-identity)
     (gl-ortho 0 1 0 1 -1 1)
     (gl-matrix-mode 'modelview)
     (gl-load-identity)
     (gl-clear-color 0.0 0.0 1.0 1.0)
     (gl-clear 'color-buffer-bit 'depth-buffer-bit 'stencil-buffer-bit)
     (gl-color 1.0 0.0 0.0) (rect 0.0 0.0 0.5 1.0)
     (gl-color 1.0 1.0 0.0) (rect 0.0 0.9 1.0 1.0)
     ;; stencil: mark x 0.6..0.8, y 0.1..0.3 without drawing color
     (gl-enable 'stencil-test)
     (gl-color-mask #f #f #f #f)
     (gl-stencil-func 'always 1 1)
     (gl-stencil-op 'keep 'keep 'replace)
     (rect 0.6 0.1 0.8 0.3)
     (gl-color-mask #t #t #t #t)
     (gl-stencil-func 'equal 1 1)
     (gl-stencil-op 'keep 'keep 'keep)
     (gl-color 0.0 1.0 0.0) (rect 0.55 0.05 0.95 0.35)
     (gl-disable 'stencil-test)
     ;; depth: near white first, then far magenta must not cover it
     (gl-enable 'depth-test)
     (gl-depth-func 'less)
     (gl-color 1.0 1.0 1.0) (rect 0.6 0.5 0.8 0.7 0.5)
     (gl-color 1.0 0.0 1.0) (rect 0.55 0.45 0.85 0.75 -0.5)
     (gl-disable 'depth-test)
     ;; a small rotating triangle (animation), in the blue area
     (gl-push-matrix)
     (gl-load-identity)
     (gl-ortho 0 1 0 1 -1 1)
     (gl-color 0.0 1.0 1.0)
     (gl-begin 'triangles)
     (gl-vertex 0.9 0.75) (gl-vertex 0.97 0.8) (gl-vertex 0.9 0.85)
     (gl-end)
     (gl-pop-matrix)
     (gl-flush))

   (define gl-canvas%
     (class canvas%
       (inherit with-gl-context swap-gl-buffers get-gl-client-size)
       (define/override (on-paint)
         (with-gl-context
          (lambda ()
            (define-values (glw glh) (get-gl-client-size))
            (draw-scene glw glh)
            (swap-gl-buffers)
            (set! frames (add1 frames)))))
       (super-new [style '(gl no-autoclear)] [gl-config (make-config)])))

   (define f (new frame% [label "GL Test"] [width 400] [height 300]))
   (define c (new gl-canvas% [parent f]))
   (send f show #t)
   (define w (find-skia-window "GL Test"))
   (check-true (and w #t) "the frame shows")
   (check-true (and (send (send c get-dc) get-gl-context) #t) "a 'gl canvas has a GL context")
   (printf "gl-test: provider ~a, renderer ~a\n" provider
           (send c with-gl-context (lambda () (gl-get-string 'renderer))))

   (define (wait-frames n)
     (define target (+ frames n))
     (for ([i (in-range 100)] #:break (>= frames target))
       (pump-events)
       (sleep 0.02))
     (pump-events))

   (define (probe-scene who)
     (define-values (cw ch) (send c get-client-size))
     (define-values (cx cy) (client->window c 0 0))
     (define (at fx fy) ; GL coordinates (y up) -> window point
       (values (+ cx (* fx cw)) (+ cy (* (- 1 fy) ch))))
     (define-syntax-rule (probe fx fy r g b what)
       (let-values ([(x y) (at fx fy)])
         (define px (skia-pixel w x y))
         (check-true (color-near? px r g b)
                     (format "~a: ~a at ~a,~a is ~a" who what fx fy px))))
     (probe 0.25 0.5 255 0 0 "red left half")
     (probe 0.75 0.85 0 0 255 "blue background")
     (probe 0.25 0.95 255 255 0 "yellow top strip (rows are not flipped)")
     (probe 0.7 0.2 0 255 0 "green where the stencil is 1")
     (unless (eq? provider 'tinygl) ; TinyGL has no stencil buffer yet
       (probe 0.58 0.08 0 0 255 "no green where the stencil is 0"))
     (probe 0.7 0.6 255 255 255 "near white square in front (depth test)")
     (probe 0.57 0.47 255 0 255 "far magenta square around it"))

   (wait-frames 1)
   (probe-scene "initial")
   (let-values ([(gw gh) (send c get-gl-client-size)]
                [(cw ch) (send c get-client-size)])
     (check-true (>= gw cw) "hires GL size is in pixels"))

   ;; resize: the framebuffer follows the canvas
   (skia-resize w 520 380)
   (wait-frames 1)
   (probe-scene "resized")

   ;; animation: refresh repaints through GL
   (define before (skia-snapshot w))
   (define n0 frames)
   (for ([i (in-range 5)]) (send c refresh) (wait-frames 1))
   (check-true (>= (- frames n0) 3) "refresh paints GL frames")

   ;; a second GL canvas in another frame, and nesting two contexts
   (define f2 (new frame% [label "GL Two"] [width 200] [height 150]))
   (define c2 (new canvas% [parent f2] [style '(gl)]
                   [paint-callback
                    (lambda (me dc)
                      (send me with-gl-context
                            (lambda ()
                              (gl-clear-color 0.0 1.0 0.0 1.0)
                              (gl-clear 'color-buffer-bit)
                              ;; nested use of the same context (gl-context%'s lock is one
                              ;; lock for all contexts, so not another canvas's)
                              (send me with-gl-context (lambda () (gl-clear-color 1.0 0.0 0.0 1.0)))
                              (gl-clear-color 0.0 0.5 0.0 1.0)
                              (gl-clear 'color-buffer-bit)
                              (send me swap-gl-buffers))))]))
   (send f2 show #t)
   (define w2 (find-skia-window "GL Two"))
   (pump-events) (sleep 0.1) (pump-events)
   (let-values ([(x y) (client->window c2 50 50)])
     (check-true (color-near? (skia-pixel w2 x y) 0 128 0)
                 (format "second canvas: ~a" (skia-pixel w2 x y))))
   ;; the first canvas is unaffected
   (send c refresh) (wait-frames 1)
   (probe-scene "after second canvas")

   ;; with-gl-context from another Racket thread
   (define other (thread (lambda () (send c with-gl-context (lambda () (gl-get-string 'version))))))
   (check-true (and (sync/timeout 5 other) #t) "with-gl-context from another thread")

   ;; swap time for a 600x600 canvas (the whole path: blit, glReadPixels, row flip, redisplay)
   (define f3 (new frame% [label "GL 600"] [width 600] [height 600]))
   (define c3 (new canvas% [parent f3] [style '(gl no-autoclear)] [gl-config (make-config)]
                   [stretchable-width #t] [stretchable-height #t]))
   (send f3 show #t)
   (pump-events)
   (define-values (gw3 gh3) (send c3 get-gl-client-size))
   (define N 30)
   (define swap-ms
     (send c3 with-gl-context
           (lambda ()
             (draw-scene gw3 gh3)
             (send c3 swap-gl-buffers)
             (define t0 (current-inexact-milliseconds))
             (for ([i (in-range N)])
               (send c3 swap-gl-buffers))
             (/ (- (current-inexact-milliseconds) t0) N))))
   (printf "gl-test: swap-gl-buffers ~ax~a px: ~a ms\n" gw3 gh3 (/ (round (* 100 swap-ms)) 100.0))
   (check-true (< swap-ms 200) "swap-gl-buffers is not pathologically slow")

   ;; make-gl-bitmap
   (define bm (make-gl-bitmap 64 48 (new gl-config%)))
   (define bdc (send bm make-dc))
   (send (send bdc get-gl-context) call-as-current
         (lambda ()
           (gl-viewport 0 0 64 48)
           (gl-clear-color 1.0 0.5 0.0 1.0)
           (gl-clear 'color-buffer-bit)
           (gl-flush)))
   (define px (make-bytes 4))
   (send bm get-argb-pixels 10 10 1 1 px)
   (check-equal? (list (bytes-ref px 1) (bytes-ref px 3)) '(255 0) (format "gl bitmap pixel ~a" px))
   (check-true (<= 120 (bytes-ref px 2) 135))

   (send f show #f)
   (send f2 show #f)
   (send f3 show #f)])
