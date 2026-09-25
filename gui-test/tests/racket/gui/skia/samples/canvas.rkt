#lang racket
;; A canvas% with a paint callback: shapes, text, a transform, clipping and a mouse-driven subclass.
;; Only the require differs from a racket/gui program.
(require racket/gui)

(define frame (new frame% [label "Canvas example"] [width 520] [height 400]))

;; 1. the guide's own example: scaled text
(define c1
  (new canvas% [parent frame] [min-height 60] [stretchable-height #f]
       [paint-callback
        (lambda (canvas dc)
          (send dc set-scale 3 3)
          (send dc set-text-foreground "blue")
          (send dc draw-text "Don't Panic!" 0 0))]))

;; 2. shapes, text, rotation, clipping and gradient-free fills
(define (paint-shapes canvas dc)
  (define-values (w h) (send canvas get-client-size))
  (send dc set-smoothing 'smoothed)
  (send dc set-brush "lightyellow" 'solid)
  (send dc set-pen "gray" 1 'solid)
  (send dc draw-rectangle 0 0 w h)
  ;; rectangles and an ellipse
  (send dc set-pen "black" 2 'solid)
  (send dc set-brush "steelblue" 'solid)
  (send dc draw-rectangle 10 10 90 60)
  (send dc set-brush "tomato" 'solid)
  (send dc draw-ellipse 110 10 90 60)
  (send dc set-brush "seagreen" 'solid)
  (send dc draw-rounded-rectangle 210 10 90 60 12)
  ;; lines, dashed, and a polygon
  (send dc set-pen "purple" 3 'solid)
  (send dc draw-line 10 90 300 90)
  (send dc set-pen (send the-pen-list find-or-create-pen "darkorange" 2 'long-dash))
  (send dc draw-line 10 100 300 100)
  (send dc set-pen "black" 1 'solid)
  (send dc set-brush "gold" 'solid)
  (send dc draw-polygon (list (cons 330 70) (cons 360 10) (cons 390 70) (cons 340 30) (cons 380 30)))
  ;; an arc (pie) and text in two sizes
  (send dc set-brush "orchid" 'solid)
  (send dc draw-arc 410 10 80 60 0 (* 1.5 pi))
  (send dc set-font (make-font #:size 16 #:weight 'bold))
  (send dc set-text-foreground "black")
  (send dc draw-text "Skia-drawn text" 10 112)
  (send dc set-font (make-font #:size 11))
  (define-values (tw th td ta) (send dc get-text-extent "Skia-drawn text"))
  (send dc draw-text (format "extent ~a x ~a" (round tw) (round th)) 10 138)
  ;; rotated text and a transformed group
  (send dc draw-text "rotated 30°" 340 140 #f 0 (/ pi 6)))
(define c2
  (new (class canvas%
         (super-new)
         (inherit get-dc)
         (define/override (on-paint)
           (define dc (get-dc))
           (paint-shapes this dc)
           ;; clipping: the circle only shows inside the clip rectangle
           (send dc set-clipping-rect 20 165 120 40)
           (send dc set-brush "crimson" 'solid) (send dc set-pen "black" 1 'solid)
           (send dc draw-ellipse 0 150 200 100)
           (send dc set-clipping-region #f)
           ;; translate and rotate
           (send dc translate 260 200)
           (send dc rotate (/ pi 8))
           (send dc set-brush "deepskyblue" 'solid)
           (send dc draw-rectangle -40 -20 80 40)
           (send dc set-text-foreground "white")
           (send dc draw-text "rotated" -24 -8)))
       [parent frame]))
;; 3. mouse and keyboard: a canvas that reports events in a label
(define info (new message% [parent frame] [label "Move the mouse over the canvas"] [stretchable-width #t]))
(define c3
  (new (class canvas%
         (super-new)
         (define/override (on-event e)
           (send info set-label (format "~a at ~a,~a" (send e get-event-type) (send e get-x) (send e get-y))))
         (define/override (on-char e)
           (send info set-label (format "key ~a" (send e get-key-code)))))
       [parent frame] [min-height 30] [stretchable-height #f]
       [paint-callback (lambda (c dc) (send dc set-text-foreground "gray") (send dc draw-text "mouse and keys here" 8 6))]))

(send frame show #t)
