#lang racket/base
(provide find-closest-monitor)

;; find-closest-monitor : real real (listof (or/c #f (list/c real real real real)))
;;                     -> (values natural real real)
;; finds the monitor that a window at `x`,`y` belongs to, and the offset of the window
;; from the monitor's origin. The elements of `monitors` have the left and top inset (as
;; in the result of get-display-left-top-inset) and the size; the first monitor is not #f
;;
;; If the point is on a monitor, that is the one. Otherwise, it is the one with the closest
;; origin, considering only the first monitor and those with no negative offset.
(define (find-closest-monitor x y monitors)
  (define (offsets m)
    (values (+ x (car m)) (+ y (cadr m))))
  (define (distance m)
    (define-values (dx dy) (offsets m))
    (sqrt (+ (* dx dx) (* dy dy))))
  (define containing
    (for/first ([m (in-list monitors)]
                [i (in-naturals)]
                #:when (and m
                            (let-values ([(dx dy) (offsets m)])
                              (and (<= 0 dx) (< dx (caddr m))
                                   (<= 0 dy) (< dy (cadddr m))))))
      i))
  (define closest
    (or containing
        (for/fold ([closest 0])
                  ([m (in-list monitors)]
                   [i (in-naturals)]
                   #:when m)
          (define-values (dx dy) (offsets m))
          (if (and (<= 0 dx) (<= 0 dy)
                   (< (distance m) (distance (list-ref monitors closest))))
              i
              closest))))
  (define-values (dx dy) (offsets (list-ref monitors closest)))
  (values closest dx dy))
