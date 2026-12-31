#lang racket/base
(require racket/class
         racket/gui/base
         framework
         rackunit)

;; Check the border and spacing of the discrete-sizes panels

(define (place p% size n #:border [border 0] #:spacing [spacing 0]
               #:align [align '(left top)] #:stretch? [stretch? #f])
  (define f (new frame% [label "discrete"]))
  (define p (new p% [parent f] [border border] [spacing spacing] [alignment align]))
  (for ([i n])
    (new canvas% [parent p] [min-width 50] [min-height 50]
         [stretchable-width stretch?] [stretchable-height stretch?]))
  (define infos (for/list ([i n]) (list 50 50 stretch? stretch?)))
  (if (eq? p% panel:horizontal-discrete-sizes%)
      (for/list ([l (in-list (send p place-children infos size 200))])
        (list (car l) (caddr l)))
      (for/list ([l (in-list (send p place-children infos 200 size))])
        (list (cadr l) (cadddr l)))))

(for ([p% (list panel:horizontal-discrete-sizes% panel:vertical-discrete-sizes%)])
  ;; without border and spacing, as before
  (check-equal? (place p% 400 2) '((0 50) (50 50)))
  (check-equal? (place p% 400 2 #:align '(right bottom)) '((300 50) (350 50)))
  (check-equal? (place p% 400 2 #:align '(center center)) '((150 50) (200 50)))
  (check-equal? (place p% 401 2 #:stretch? #t) '((0 201) (201 200)))

  (check-equal? (place p% 400 2 #:border 20 #:spacing 10) '((20 50) (80 50)))
  (check-equal? (place p% 400 2 #:border 20 #:spacing 10 #:align '(right bottom))
                '((270 50) (330 50)))
  (check-equal? (place p% 400 2 #:border 20 #:spacing 10 #:align '(center center))
                '((145 50) (205 50)))
  (check-equal? (place p% 400 2 #:border 20 #:spacing 10 #:stretch? #t)
                '((20 175) (205 175)))
  ;; no room for the children: the smallest sizes
  (check-equal? (place p% 100 2 #:border 20) '((20 50) (70 50)))

  ;; the minimum size has room for the border and the spacing
  (define f (new frame% [label "discrete"]))
  (define p (new p% [parent f] [border 20] [spacing 10]))
  (for ([i 2])
    (new canvas% [parent p] [min-width 50] [min-height 50]
         [stretchable-width #f] [stretchable-height #f]))
  (define-values (w h) (send p container-size '((50 50 #f #f) (50 50 #f #f))))
  (check-equal? (if (eq? p% panel:horizontal-discrete-sizes%) (list w h) (list h w))
                (list (+ 20 50 10 50 20) (+ 20 50 20)))
  (check-not-exn (lambda () (send f show #t) (sleep/yield 0.2)))
  (send f show #f))
