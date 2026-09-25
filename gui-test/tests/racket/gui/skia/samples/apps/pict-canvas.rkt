#lang racket/gui
;; slideshow's pict library drawn on a canvas% (draw-pict goes through the dc<%> methods)
(require pict)
(define p (vc-append 10
                     (colorize (filled-ellipse 80 50) "orange")
                     (hc-append 10 (rectangle 40 30) (text "pict on Skia" '() 18))
                     (cloud 90 40)))
(define f (new frame% [label "pict"] [width 320] [height 260]))
(new canvas% [parent f] [paint-callback (lambda (c dc) (draw-pict (inset p 10) dc 10 10))])
(send f show #t)
