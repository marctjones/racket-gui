#lang racket/base
(require racket/class
         racket/gui/base
         racket/port
         mrlib/terminal
         rackunit)

;; Check that output to in-terminal can be cut anywhere,
;; and can be something other than UTF-8

(define (find-text w)
  (for/or ([c (in-list (send w get-children))])
    (cond
      [(is-a? c editor-canvas%) (send c get-editor)]
      [(is-a? c area-container<%>) (find-text c)]
      [else #f])))

;; What the window shows after `write-output`, or the message of the exception
(define (shown write-output)
  (define frame (new frame% [label "terminal"]))
  (define problem #f)
  (define term
    (in-terminal #:container frame
                 (lambda (eventspace top)
                   (with-handlers ([exn:fail? (lambda (x) (set! problem (exn-message x)))])
                     (write-output)))))
  (yield (send term can-close-evt))
  (for ([i 5]) (sleep/yield 0.01))
  (begin0
    (or problem (send (find-text frame) get-text))
    (send term close)))

(define (write-pieces . pieces)
  (lambda () (for ([p (in-list pieces)]) (write-bytes p) (flush-output))))

(check-equal? (shown (write-pieces #"plain" #" text")) "plain text")
(check-equal? (shown (write-pieces #"a\316" #"\273b")) "aλb")

(define all-lengths "aλ€𝄞z")
(check-equal? (shown (apply write-pieces
                            (for/list ([b (in-bytes (string->bytes/utf-8 all-lengths))]) (bytes b))))
              all-lengths)

(define long (string-append "a" (make-string 5000 #\λ)))
(define result
  (shown (lambda () (copy-port (open-input-bytes (string->bytes/utf-8 long)) (current-output-port)))))
(check-true (equal? result long) (substring result 0 (min 100 (string-length result))))

;; Not UTF-8
(check-equal? (shown (write-pieces #"a\377b")) "a\uFFFDb")
(check-equal? (shown (write-pieces #"a\316" #"b")) "a\uFFFDb")
(check-equal? (shown (write-pieces #"a\355\240" #"b")) "a\uFFFD\uFFFDb")

;; Output and errors are cut independently
(check-equal? (shown (lambda ()
                       (write-bytes #"\316") (flush-output)
                       (write-bytes #"e" (current-error-port))
                       (write-bytes #"\273") (flush-output)))
              "eλ")
