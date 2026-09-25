#lang racket/base
;; macOS live resize: AppKit runs its resize loop inside the `sendEvent:` of the press, in
;; atomic mode, where Racket threads do not run. The host sends that press from the
;; window's eventspace at a retry point, and on each windowDidResize: of a live resize the
;; surface runs the window's queued work (the resize, the layout, the canvas repaints) and
;; presents, all without leaving atomic mode. This test resizes the NSWindow in atomic mode
;; at a retry point, as AppKit does, and checks what the layer shows before returning.
;; PLT_SKIA_LIVE=1 only (opens a window).
(require "live-env.rkt")
(require racket/class
         racket/gui/base
         ffi/unsafe
         ffi/unsafe/objc
         (only-in mred/private/wx/common/freeze call-as-nonatomic-retry-point)
         (only-in mred/private/wx/cocoa/types _NSString _NSSize make-NSSize)
         rackunit)

(when (and (getenv "PLT_SKIA_LIVE") (eq? (system-type) 'macosx))
  (import-class NSApplication)
  (define f (new frame% [label "Live Resize"] [width 300] [height 200]))
  (new canvas% [parent f]
       [paint-callback (lambda (c dc)
                         (define-values (w h) (send c get-client-size))
                         (send dc set-pen "black" 1 'transparent)
                         (send dc set-brush "red" 'solid)
                         (send dc draw-rectangle (- w 30) 0 30 h))])
  (send f show #t)
  (let loop ([n 0]) (when (< n 30) (yield) (sleep 0.02) (loop (add1 n))))
  (define nswin
    (let ([wins (tell (tell NSApplication sharedApplication) windows)])
      (for/or ([i (in-range (tell #:type _long wins count))])
        (define w (tell wins objectAtIndex: #:type _long i))
        (and (equal? (tell #:type _NSString w title) "Live Resize") w))))
  (define owner (get-ivar nswin owner))
  (define scale (send owner get-backing-scale))
  (define seen #f)
  (call-as-nonatomic-retry-point
   (lambda ()
     ;; atomic mode, in the frame's eventspace thread, as inside AppKit's resize loop
     (tellv nswin setContentSize: #:type _NSSize (make-NSSize 500.0 260.0))
     (send owner notify 'live-resize)
     (set! seen (send owner presented-argb-at
                      (inexact->exact (floor (* scale 485))) (inexact->exact (floor (* scale 100)))))))
  (check-equal? seen '(255 255 0 0) "the new right edge was painted and presented during the live resize")
  (send f show #f))
