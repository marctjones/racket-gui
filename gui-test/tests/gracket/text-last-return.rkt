#lang racket/gui
(require rackunit)

;; Check the line ends in a text file, also at the very end

(define (load str)
  (define t (new text%))
  (send t insert-port (open-input-string str) 'text)
  (send t get-text))

(check-equal? (load "ab\r") "ab\n")
(check-equal? (load "\r") "\n")
(check-equal? (load "a\rb\r") "a\nb\n")
(check-equal? (load "ab\r\r") "ab\n\n")
(check-equal? (load "ab\r\n") "ab\n")
(check-equal? (load "ab\n") "ab\n")
(check-equal? (load "ab") "ab")
(check-equal? (load "") "")

;; The file is read in blocks of 1024 characters
(for ([n '(1022 1023 1024 2047)])
  (define a (make-string n #\a))
  (check-equal? (load (string-append a "\r")) (string-append a "\n"))
  (check-equal? (load (string-append a "\r\n")) (string-append a "\n"))
  (check-equal? (load (string-append a "\r\nb")) (string-append a "\nb"))
  (check-equal? (load (string-append a "\rb")) (string-append a "\nb")))
