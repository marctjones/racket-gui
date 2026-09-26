#lang racket/base
(require "harness.rkt" racket/class racket/gui/base rackunit racket/list webgpu webgpu/canvas)

;; the scene, in normalized coordinates 0..1 with y down (row order of the bitmap):
;;  blue background; red left half; yellow strip at the top; a near white square drawn FIRST and a far magenta
;;  square drawn after it around the same place (depth test: white stays in front)
(define (quad x0 y0 x1 y1 z r g b)   ; 0..1 y-down -> clip space
  (define (cx x) (- (* 2 x) 1)) (define (cy y) (- 1 (* 2 y)))
  (define (v x y) (list (cx x) (cy y) z r g b))
  (append (v x0 y0) (v x1 y0) (v x0 y1) (v x1 y0) (v x1 y1) (v x0 y1)))
(define verts
  (floats->bytes
   (append (quad 0.45 0.4 0.65 0.6 0.2 1.0 1.0 1.0)     ; near white
           (quad 0.40 0.35 0.70 0.65 0.8 1.0 0.0 1.0)   ; far magenta
           (quad 0.0 0.0 0.5 1.0 0.9 1.0 0.0 0.0)       ; red left half (far)
           (quad 0.0 0.0 1.0 0.1 0.5 1.0 1.0 0.0))))    ; yellow strip
(define wgsl "
struct VOut { @builtin(position) pos: vec4<f32>, @location(0) col: vec3<f32> };
@vertex fn vs(@location(0) p: vec3<f32>, @location(1) c: vec3<f32>) -> VOut {
  var o: VOut; o.pos = vec4(p, 1.0); o.col = c; return o; }
@fragment fn fs(v: VOut) -> @location(0) vec4<f32> { return vec4(v.col, 1.0); }")

(define frames 0)
(define pipeline #f) (define vbuf #f)
(define (draw! ctx)
  (define dev (send ctx get-device))
  (unless pipeline
    (define m (create-shader-module dev wgsl))
    (set! pipeline (create-render-pipeline dev #:vertex-module m #:fragment-module m
                     #:vertex-buffers (list (make-vertex-layout 24 '((float32x3 0 0) (float32x3 12 1))))
                     #:targets (list (make-color-target (send ctx get-format)))
                     #:depth (make-depth-state)))
    (set! vbuf (create-buffer dev #:contents verts #:usage '(vertex))))
  (define enc (create-command-encoder dev))
  (define rp (begin-render-pass enc #:color (list (make-color-attachment (send ctx get-color-view) #:clear '(0.0 0.0 1.0 1.0)))
                                #:depth (make-depth-attachment (send ctx get-depth-view))))
  (render-pass-set-pipeline! rp pipeline) (render-pass-set-vertex-buffer! rp 0 vbuf)
  (render-pass-draw! rp (quotient (bytes-length verts) 24))
  (render-pass-end! rp)
  (queue-submit! dev (list (command-encoder-finish enc)))
  (set! frames (add1 frames)))

(define wgpu-canvas%
  (class canvas%
    (inherit get-webgpu-context)
    (define/override (on-paint)
      (define ctx (get-webgpu-context))
      (when ctx (send ctx render! draw!)))
    (super-new [style '(webgpu no-autoclear)])))

(define f (new frame% [label "WebGPU Test"] [width 400] [height 300]))
(define c (new wgpu-canvas% [parent f]))
(send f show #t)
(define w (find-skia-window "WebGPU Test"))
(check-true (and w #t) "the frame shows")
(define ctx (send c get-webgpu-context))
(check-true (and ctx #t) "a 'webgpu canvas has a webgpu-context%")
(printf "webgpu-test: adapter ~s\n" (adapter-info (request-adapter)))

(define (wait-frames n)
  (define target (+ frames n))
  (for ([i (in-range 200)] #:break (>= frames target))
    (send c refresh)
    (pump-events) (sleep 0.02))
  (pump-events) (sleep 0.05) (pump-events))

(define (probe-scene who)
  (define-values (cw ch) (send c get-client-size))
  (define-values (cx cy) (client->window c 0 0))
  (define (at fx fy) (values (+ cx (* fx cw)) (+ cy (* fy ch))))
  (define-syntax-rule (probe fx fy r g b what)
    (let-values ([(x y) (at fx fy)])
      (define px (skia-pixel w x y))
      (check-true (color-near? px r g b) (format "~a: ~a at ~a,~a is ~a" who what fx fy px))))
  (probe 0.25 0.5 255 0 0 "red left half")
  (probe 0.8 0.85 0 0 255 "blue background")
  (probe 0.25 0.05 255 255 0 "yellow top strip (rows are not flipped)")
  (probe 0.55 0.5 255 255 255 "near white square in front (depth test)")
  (probe 0.42 0.5 255 0 255 "far magenta square around it"))

(wait-frames 1)
(probe-scene "initial")
(let-values ([(cw ch) (send c get-client-size)] [(tw th) (send ctx get-size*)])
  (check-equal? (list tw th) (let-values ([(a b) (send c get-scaled-client-size)]) (list a b)) "targets follow the canvas size")
  (printf "webgpu-test: canvas ~ax~a, target ~ax~a, timings ~s\n" cw ch tw th (send ctx get-timings)))
(skia-resize w 520 380)
(wait-frames 1)
(probe-scene "resized")
(define n0 frames)
(for ([i 5]) (wait-frames 1))
(check-true (>= (- frames n0) 3) "refresh paints WebGPU frames")
(printf "webgpu-test: timings after ~a frames ~s\n" frames (send ctx get-timings))
(send f show #f)
