#lang racket/gui
;; The M1 program: a plain racket/gui frame with a message, a button whose
;; callback changes the message, and a canvas drawing shapes and text.
(provide f msg btn cnv clicks)

(define f (new frame% [label "Hello Skia"] [width 400] [height 300]))
(define msg (new message% [parent f] [label "Hello, world!"] [stretchable-width #t]))
(define clicks 0)
(define btn
  (new button% [parent f] [label "Click me"]
       [callback (lambda (b e)
                   (set! clicks (add1 clicks))
                   (send msg set-label (format "Clicked ~a time~a" clicks (if (= clicks 1) "" "s"))))]))
(define cnv
  (new canvas% [parent f]
       [paint-callback
        (lambda (c dc)
          (send dc set-smoothing 'smoothed)
          (send dc set-pen (make-pen #:style 'transparent))
          (send dc set-brush (make-brush #:color (make-color 70 130 180)))
          (send dc draw-rectangle 10 10 80 50)
          (send dc set-brush (make-brush #:color (make-color 255 165 0)))
          (send dc draw-ellipse 110 10 60 60)
          (send dc set-pen (make-pen #:color "darkgreen" #:width 3))
          (send dc draw-line 190 10 260 70)
          (send dc set-font (make-font #:size 16 #:weight 'bold))
          (send dc draw-text "Canvas text" 10 80))]))
(send f show #t)
