#lang racket/gui
(require rackunit)

;; Check that the scroll position stays within a new, smaller range

(define f (new frame% [label "Scroll"] [width 200] [height 200]))
(define c (new canvas% [parent f] [style '(hscroll vscroll)]))
(send f show #t)
(sleep/yield 0.2)
(send c init-manual-scrollbars 10 10 2 2 8 8)
(for ([which '(horizontal vertical)])
  (check-equal? (send c get-scroll-pos which) 8)
  (send c set-scroll-range which 9)
  (check-equal? (send c get-scroll-pos which) 8)
  (send c set-scroll-range which 3)
  (check-equal? (send c get-scroll-range which) 3)
  (check-equal? (send c get-scroll-pos which) 3)
  (send c set-scroll-range which 20)
  (check-equal? (send c get-scroll-pos which) 3))
(send f show #f)
