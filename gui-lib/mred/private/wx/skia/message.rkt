#lang racket/base
(require racket/class
         "local.rkt"
         racket/draw
         "item.rkt"
         "theme.rkt"
         "../../syntax.rkt")

(provide (protect-out message%
                      draw-icon))

;; The standard icons ('app 'caution 'stop) are drawn, not loaded.
(define ICON-SIZE 64)

(define (draw-icon dc sym x y [size ICON-SIZE])
  (define s (/ size 64.0))
  (case sym
    [(caution)
     (send dc set-pen (make-pen #:color (make-color #xC0 #x80 #x00) #:width (* 2 s) #:join 'round))
     (send dc set-brush (make-brush #:color (make-color #xFF #xC8 #x3D)))
     (send dc draw-polygon (list (cons (* 32 s) (* 6 s)) (cons (* 60 s) (* 56 s)) (cons (* 4 s) (* 56 s)))
           x y)
     (send dc set-pen (make-pen #:style 'transparent))
     (send dc set-brush (make-brush #:color (make-color #x30 #x20 #x00)))
     (send dc draw-rounded-rectangle (+ x (* 29 s)) (+ y (* 22 s)) (* 6 s) (* 20 s) (* 3 s))
     (send dc draw-ellipse (+ x (* 29 s)) (+ y (* 45 s)) (* 6 s) (* 6 s))]
    [(stop)
     (send dc set-pen (make-pen #:style 'transparent))
     (send dc set-brush (make-brush #:color (make-color #xC4 #x2B #x1C)))
     (send dc draw-ellipse (+ x (* 4 s)) (+ y (* 4 s)) (* 56 s) (* 56 s))
     (send dc set-brush (make-brush #:color "white"))
     (send dc draw-rounded-rectangle (+ x (* 16 s)) (+ y (* 28 s)) (* 32 s) (* 8 s) (* 2 s))]
    [else ; app
     (send dc set-pen (make-pen #:style 'transparent))
     (send dc set-brush (make-brush #:color (make-color #x3C #x5C #xA8)))
     (send dc draw-rounded-rectangle (+ x (* 6 s)) (+ y (* 6 s)) (* 52 s) (* 52 s) (* 12 s))
     (send dc set-brush (make-brush #:color (make-color #xB8 #x36 #x36)))
     (send dc draw-ellipse (+ x (* 18 s)) (+ y (* 18 s)) (* 28 s) (* 28 s))
     (send dc set-pen (make-pen #:color "white" #:width (* 3 s) #:cap 'round))
     (send dc draw-line (+ x (* 26 s)) (+ y (* 26 s)) (+ x (* 38 s)) (+ y (* 38 s)))
     (send dc draw-line (+ x (* 38 s)) (+ y (* 26 s)) (+ x (* 26 s)) (+ y (* 38 s)))]))

(defclass message% item%
  (init parent label
        x y
        style font)
  (init-field color)
  (inherit get-view redraw is-enabled-to-root? get-control-font)

  (define lbl label)
  (define init-font (or font control-font))

  (define/private (natural-size)
    (cond
      [(symbol? lbl) (values ICON-SIZE ICON-SIZE)]
      [else (label-size lbl init-font)]))

  (define-values (nw nh) (natural-size))

  (super-new [parent parent]
             [view (make-item-view x y nw nh)]
             [callback void]
             [font font]
             [no-show? (memq 'deleted style)])

  (define/override (set-label label)
    (set! lbl label)
    (redraw))
  (define/override (get-label) lbl)

  (define/override (can-accept-focus?) #f)

  (define/public (set-preferred-size)
    (define-values (w h) (natural-size))
    (define v (get-view))
    (send v set-frame (send v get-x) (send v get-y) w h)
    #t)

  (define/public (get-color) color)
  (define/public (set-color c)
    (set! color c)
    (redraw))

  (define/public (get-font) (get-control-font))

  (define/override (draw-control dc w h)
    (define fg (cond
                 [(not (is-enabled-to-root?)) (T 'text-dis)]
                 [color color]
                 [else (T 'text)]))
    (cond
      [(symbol? lbl) (draw-icon dc lbl (/ (- w ICON-SIZE) 2) (/ (- h ICON-SIZE) 2))]
      [(string? lbl)
       (draw-text-in dc (strip-mnemonic lbl) 0 (/ (- h (let-values ([(w h) (label-size lbl (get-control-font))]) h)) 2)
                     fg (get-control-font))]
      [else (draw-label dc lbl 0 0 w h fg (get-control-font) #:align 'left)])))
