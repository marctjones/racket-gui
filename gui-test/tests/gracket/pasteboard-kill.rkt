#lang racket/gui
(require rackunit)

;; Check that `kill` replaces what is on the clipboard

(define pb (new pasteboard%))
(define a (make-object string-snip% "a"))
(define b (make-object string-snip% "b"))
(send pb insert a 0 0)
(send pb insert b 20 0)
(send pb set-selected a)
(send pb copy)
(send pb set-selected b)
(send pb kill)
(check-eq? (send pb find-first-snip) a)
(check-false (send a next))
(check-equal? (send the-clipboard get-clipboard-string 0) "b")

;; `cut` can still add to it
(send pb set-selected a)
(send pb cut #t)
(check-equal? (send the-clipboard get-clipboard-string 0) "ba")
