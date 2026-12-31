#lang racket/base
(require racket/class
         racket/gui/base
         framework
         rackunit)

;; Check that the children of a dragable panel stay inside the panel
;; when several of them are at their minimum size

(define (sizes panel% dim-mins percentages total)
  (define f (new frame% [label "dragable"] [width 600] [height 600]))
  (define p (new panel% [parent f]))
  (for ([m (in-list dim-mins)])
    (new canvas% [parent p] [min-width m] [min-height m]))
  (send p set-percentages percentages)
  (define infos (for/list ([m (in-list dim-mins)]) (list m m #t #t)))
  (define gap 5)
  (if (eq? panel% panel:horizontal-dragable%)
      (for/list ([l (in-list (send p place-children infos total 100))])
        (list (car l) (caddr l)))
      (for/list ([l (in-list (send p place-children infos 100 total))])
        (list (cadr l) (cadddr l)))))

(for* ([panel% (list panel:horizontal-dragable% panel:vertical-dragable%)]
       [c (in-list '(((50 50 50) (9/10 1/20 1/20))
                     ((50 50 50) (1/20 9/10 1/20))
                     ((50 50 50) (1/20 1/20 9/10))
                     ((50 50 50 50) (7/10 1/10 1/10 1/10))
                     ((10 10 10) (1/3 1/3 1/3))
                     ((50 10) (1/100 99/100))))]
       [total (in-list '(300 500))])
  (define placed (sizes panel% (car c) (cadr c) total))
  (with-check-info (['minimums (car c)] ['percentages (cadr c)] ['total total] ['placed placed])
    (for ([l (in-list placed)] [m (in-list (car c))])
      (check >= (cadr l) m))
    ;; one after the other
    (for ([l (in-list placed)] [n (in-list (cdr placed))])
      (check <= (+ (car l) (cadr l)) (car n)))
    ;; the last one ends at the end of the panel
    (define end (apply + (car (reverse placed))))
    (check <= end total)
    (check > end (- total 5))))
