#lang racket/gui
(require rackunit)

;; Check undo and redo of a style change in a pasteboard, and that an
;; error during undo doesn't leave the editor in the middle of the undo

(define (size-of snip)
  (send (send snip get-style) get-size))

(let ()
  (define pb (new pasteboard%))
  (define a (make-object string-snip% "a"))
  (define b (make-object string-snip% "b"))
  (send pb set-max-undo-history 'forever)
  (send pb insert a 10 10)
  (send pb insert b 50 10)
  ;; Makes sure that the changes below aren't undone together with the insertions
  (send pb begin-edit-sequence)
  (send pb end-edit-sequence)
  (define a-size (size-of a))
  (define b-size (size-of b))

  (send pb change-style (make-object style-delta% 'change-size 40) a)
  (check-equal? (size-of a) 40)
  (send pb undo)
  (check-equal? (size-of a) a-size)
  (check-equal? (size-of b) b-size)
  (check-false (send pb in-edit-sequence?))
  (send pb redo)
  (check-equal? (size-of a) 40)
  (send pb undo)
  (check-equal? (size-of a) a-size)

  ;; Several snips at once
  (send pb select-all)
  (send pb change-style (make-object style-delta% 'change-size 30))
  (check-equal? (list (size-of a) (size-of b)) '(30 30))
  (send pb undo)
  (check-equal? (list (size-of a) (size-of b)) (list a-size b-size)))

(for ([class (list text% pasteboard%)]
      #:when #t
      [emacs? '(#f #t)])
  (define e (new class))
  (define undone '())
  (send e set-max-undo-history 'forever)
  (send e set-undo-preserves-all-history emacs?)
  (send e add-undo (lambda () (set! undone (cons 'first undone)) #f))
  (send e add-undo (lambda () (error "failed on purpose")))
  (check-exn #rx"failed on purpose" (lambda () (send e undo)))
  (check-false (send e in-edit-sequence?))
  (send e undo)
  (check-equal? undone '(first) "undo still works")
  (check-false (send e in-edit-sequence?)))
