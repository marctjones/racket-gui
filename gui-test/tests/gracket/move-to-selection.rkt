#lang racket/base
(require racket/class
         framework
         rackunit)

;; Check that move-to in text:basic<%> doesn't depend on the selection

(define (move sel-start sel-end start end #:method [method 'move-to])
  (define a (new text:basic%))
  (define b (new text:basic%))
  (send a insert "hello world")
  (send b insert "[]")
  (send a set-position sel-start sel-end)
  (if (eq? method 'move-to)
      (send a move-to b start end 1)
      (send a move/copy-to-edit b start end 1))
  (list (send a get-text) (send b get-text)))

(for ([method (in-list '(move-to move/copy-to-edit))])
  (for* ([sel-start (in-range 0 12)]
         [sel-end (in-range sel-start 12)])
    (check-equal? (move sel-start sel-end 0 5 #:method method) '(" world" "[hello]")))
  (check-equal? (move 0 0 6 11 #:method method) '("hello " "[world]"))
  (check-equal? (move 0 0 6 100 #:method method) '("hello " "[world]"))
  (check-equal? (move 0 0 3 3 #:method method) '("hello world" "[]")))

;; In the same editor
(define t (new text:basic%))
(send t insert "hello world")
(send t set-position 0)
(send t move-to t 0 5 11)
(check-equal? (send t get-text) " worldhello")
(send t set-position 0)
(send t move-to t 6 11 0)
(check-equal? (send t get-text) "hello world")
