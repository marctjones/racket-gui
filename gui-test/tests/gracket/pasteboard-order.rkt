#lang racket/gui
(require rackunit)

;; Check changing the order of snips in a pasteboard, including at the ends

(define (make)
  (define pb (new pasteboard%))
  (define snips
    (for/list ([name '("a" "b" "c")])
      (define snip (make-object string-snip% name))
      (send pb insert snip #f)
      snip))
  (values pb snips))

;; From front to back, and from back to front
(define (order pb)
  (define front-to-back
    (let loop ([snip (send pb find-first-snip)])
      (if snip
          (cons (send snip get-text 0 1) (loop (send snip next)))
          '())))
  (define back-to-front
    (let loop ([snip (and (pair? front-to-back) (last-snip pb))])
      (if snip
          (cons (send snip get-text 0 1) (loop (send snip previous)))
          '())))
  (check-equal? (reverse back-to-front) front-to-back)
  (string-append* front-to-back))
(define (last-snip pb)
  (let loop ([snip (send pb find-first-snip)])
    (define next (send snip next))
    (if next (loop next) snip)))

(define (check-move expected move)
  (define-values (pb snips) (make))
  (check-equal? (order pb) "abc")
  (apply move pb snips)
  (check-equal? (order pb) expected))

(check-move "abc" (lambda (pb a b c) (send pb raise a)))
(check-move "bac" (lambda (pb a b c) (send pb raise b)))
(check-move "acb" (lambda (pb a b c) (send pb raise c)))
(check-move "bac" (lambda (pb a b c) (send pb lower a)))
(check-move "acb" (lambda (pb a b c) (send pb lower b)))
(check-move "abc" (lambda (pb a b c) (send pb lower c)))
(check-move "cab" (lambda (pb a b c) (send pb set-before c #f)))
(check-move "bca" (lambda (pb a b c) (send pb set-after a #f)))
(check-move "abc" (lambda (pb a b c) (send pb set-before a #f)))

;; Raising the front snip is not a change, and a lone snip can't move
(let ()
  (define pb (new pasteboard%))
  (define a (make-object string-snip% "a"))
  (send pb insert a)
  (send pb set-modified #f)
  (send pb raise a)
  (send pb lower a)
  (check-equal? (order pb) "a")
  (check-false (send pb is-modified?)))
