#lang racket/base
;; macOS clipboard images through the host (a private pasteboard, not the user's):
;; a bitmap round-trips as PNG; an image that another application put there as TIFF
;; only is read too; text still works. No window is shown.
(require racket/class
         racket/draw
         ffi/unsafe
         ffi/unsafe/objc
         (only-in mred/private/wx/cocoa/types _NSString)
         rackunit)

(when (eq? (system-type) 'macosx)
  (void (putenv "PLT_SKIA_PASTEBOARD" (format "racket-skia-test-~a" (current-milliseconds))))
  (define host% (dynamic-require 'mred/private/wx/skia/host-cocoa 'host%))
  (define host (new host%))
  (define bm (make-bitmap 30 20 #f))
  (define dc (send bm make-dc))
  (send dc set-background (make-color 10 200 30))
  (send dc clear)
  (send dc set-brush (make-brush #:color (make-color 250 0 0)))
  (send dc set-pen (make-pen #:style 'transparent))
  (send dc draw-rectangle 5 5 10 10)
  (define (px b x y) (let ([p (make-bytes 4)]) (send b get-argb-pixels x y 1 1 p) (bytes->list p)))
  (send host set-clipboard-bitmap! bm)
  (define got (send host clipboard-bitmap))
  (check-true (and got #t) "a bitmap comes back")
  (check-equal? (list (send got get-width) (send got get-height)) '(30 20))
  (check-equal? (px got 8 8) '(255 250 0 0))
  (check-equal? (px got 25 15) '(255 10 200 30))
  ;; TIFF only, as some applications write it
  (import-class NSPasteboard NSBitmapImageRep NSData)
  (define pb (tell NSPasteboard pasteboardWithName: #:type _NSString (getenv "PLT_SKIA_PASTEBOARD")))
  (define tiff (tell pb dataForType: #:type _NSString "public.tiff"))
  (check-true (and tiff #t) "TIFF is written as well")
  (tellv pb clearContents)
  (tellv pb setData: tiff forType: #:type _NSString "public.tiff")
  (define got2 (send host clipboard-bitmap))
  (check-true (and got2 (equal? (px got2 8 8) '(255 250 0 0))) "a TIFF-only image is read")
  ;; text
  (send host set-clipboard-text! "héllo")
  (check-equal? (send host clipboard-text) "héllo")
  (check-false (send host clipboard-bitmap) "no image after text replaced it")
  (tellv pb releaseGlobally))
