#lang racket/base
(require racket/class
         racket/gui/base
         framework
         rackunit)

;; Check that a long string that is written without
;; a flush isn't shown in small pieces, one for each tick

(define (show-after bstr seconds)
  (define t (new (text:ports-mixin (text:wide-snip-mixin text:basic%))))
  (define o (send t get-out-port))
  (thread (lambda () (write-bytes bstr o)))
  (define end (+ (current-inexact-milliseconds) (* 1000 seconds)))
  (let loop ()
    (when (and (< (current-inexact-milliseconds) end)
               (< (send t last-position) (string-length (bytes->string/utf-8 bstr #\?))))
      (sleep/yield 0.01)
      (loop)))
  (send t get-text))

(define (check-shown bstr)
  (check-equal? (string-length (show-after bstr 4))
                (string-length (bytes->string/utf-8 bstr)))
  (check-true (equal? (show-after bstr 4) (bytes->string/utf-8 bstr))))

(check-shown #"short")
(check-shown (apply bytes-append (for/list ([i 5000]) (string->bytes/utf-8 (format "~a\n" i)))))
;; characters of several bytes, that don't fit evenly in the pieces
(check-shown (string->bytes/utf-8 (string-append "a" (make-string 8000 #\λ))))
(exit)
