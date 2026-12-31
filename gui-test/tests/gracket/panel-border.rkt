#lang racket/gui
(require rackunit)

;; Check where a `panel%` with a border places its children

(define (position panel% border alignment stretch?)
  (define f (new frame% [label "Border"]))
  (define p (new panel% [parent f] [border border] [alignment alignment]
                 [min-width 400] [min-height 380]
                 [stretchable-width #f] [stretchable-height #f]))
  (define c (new canvas% [parent p] [min-width 50] [min-height 30]
                 [stretchable-width stretch?] [stretchable-height stretch?]))
  (send f reflow-container)
  (list (send c get-x) (send c get-y) (send c get-width) (send c get-height)))

(for* ([border '(0 40)]
       [h '(left center right)]
       [v '(top center bottom)]
       [stretch? '(#f #t)])
  (define expected
    (if stretch?
        (list border border (- 400 (* 2 border)) (- 380 (* 2 border)))
        (list (case h [(left) border] [(center) 175] [(right) (- 400 border 50)])
              (case v [(top) border] [(center) 175] [(bottom) (- 380 border 30)])
              50 30)))
  (check-equal? (position panel% border (list h v) stretch?) expected
                (format "~a ~a ~a ~a" border h v stretch?))
  ;; A panel that places its children in a row agrees when there is only one
  (check-equal? (position vertical-panel% border (list h v) stretch?) expected
                (format "vertical ~a ~a ~a ~a" border h v stretch?))
  (check-equal? (position horizontal-panel% border (list h v) stretch?) expected
                (format "horizontal ~a ~a ~a ~a" border h v stretch?)))
