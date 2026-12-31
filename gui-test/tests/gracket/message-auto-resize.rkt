#lang racket/gui
(require rackunit)

;; Check that automatic resizing of a message can be turned on and off

(define f (new frame% [label "Message"]))
(define m (new message% [parent f] [label "a"]))
(define long (make-string 50 #\m))

(check-false (send m auto-resize))
(send m auto-resize #t)
(check-true (send m auto-resize))
(send m set-label long)
(define wide (send m min-width))
(check-true (> wide 100))

(send m auto-resize #f)
(check-false (send m auto-resize))
(send m set-label "a")
(check-equal? (send m min-width) wide)

(send m auto-resize 'yes)
(check-true (send m auto-resize))
(check-true (< (send m min-width) wide))
