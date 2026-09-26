#lang racket/base
;; WebGPU for the skia platform: a 'webgpu canvas owns a webgpu-context% (the racket-webgpu package, loaded only
;; when such a canvas asks for it) that renders into a BGRA colour texture at the canvas size; presenting reads
;; the texture back into the canvas's racket/draw bitmap, which canvas.rkt draws like the gl bitmap.
(require racket/class
         ffi/unsafe
         ffi/unsafe/atomic
         racket/lazy-require
         racket/draw/private/local
         racket/draw/unsafe/cairo)

(lazy-require [webgpu/canvas (make-webgpu-context)])

(provide (protect-out make-canvas-webgpu-context
                      copy-rows-into-bitmap!
                      log-webgpu-unavailable))

;; get-size : -> (values w h) in pixels; present : bytes-pointer stride w h -> void
;; Returns a webgpu-context%, or #f (reason logged) when racket-webgpu or a GPU adapter is not available.
(define (make-canvas-webgpu-context get-size present #:depth? [depth? #t])
  (with-handlers ([exn:fail? (lambda (e) (log-webgpu-unavailable (exn-message e)) #f)])
    (make-webgpu-context get-size present #:depth? depth?)))

(define logged? #f)
(define (log-webgpu-unavailable why)
  (unless logged?
    (set! logged? #t)
    (log-message (current-logger) 'error 'racket/gui
                 (format "skia: 'webgpu canvas: WebGPU is not available: ~a" why) #f)))

;; rows of BGRA8 pixels (premultiplied, the byte order of Cairo's ARGB32) -> the bitmap's surface
(define (copy-rows-into-bitmap! p stride w h bm)
  (define s (send bm get-cairo-surface))
  (define dst (cairo_image_surface_get_data* s))
  (define dstride (cairo_image_surface_get_stride s))
  (define rows (min h (cairo_image_surface_get_height s)))
  (define bytes-per-row (* 4 (min w (cairo_image_surface_get_width s))))
  (call-as-atomic
   (lambda ()
     (for ([y (in-range rows)])
       (memcpy (ptr-add dst (* y dstride)) (ptr-add p (* y stride)) bytes-per-row))
     (cairo_surface_mark_dirty s))))
