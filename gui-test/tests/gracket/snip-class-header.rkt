#lang racket/gui
(require rackunit)

;; Check that the header of a snip class is saved once and read back, and
;; that a file without such headers stays as it was

(define log '())
(define header #f)

(define header-class%
  (class snip-class%
    (inherit set-classname set-version)
    (super-new)
    (set-classname "tests/gracket/snip-class-header")
    (set-version 1)
    (define/override (write-header f)
      (set! log (cons 'write-header log))
      (when header (send f put header))
      #t)
    (define/override (read-header f)
      (set! log (cons (list 'read-header (send f get-bytes)) log))
      #t)
    (define/override (read f)
      (set! log (cons 'read log))
      (new header-snip%))))

(define header-snip%
  (class snip%
    (super-new)
    (inherit set-snipclass)
    (set-snipclass the-class)
    (define/override (copy) (new header-snip%))
    (define/override (write f) (void))))

(define the-class (new header-class%))
(send (get-the-snip-class-list) add the-class)

(define (save class)
  (define e (new class))
  (send e insert (new header-snip%))
  (send e insert (make-object string-snip% "text"))
  (send e insert (new header-snip%))
  (define o (open-output-bytes))
  (send e save-port o 'standard)
  (get-output-bytes o))

(for ([class (list text% pasteboard%)])
  (set! header #"some data")
  (set! log '())
  (define saved (save class))
  (check-equal? log '(write-header))

  (set! log '())
  (define e (new class))
  (send e insert-port (open-input-bytes saved))
  (check-equal? (reverse log) '((read-header #"some data") read read))

  ;; A class that writes no header isn't mentioned
  (set! header #f)
  (set! log '())
  (define saved-without (save class))
  (check-equal? log '(write-header))
  (set! log '())
  (send (new class) insert-port (open-input-bytes saved-without))
  (check-equal? log '(read read))
  ;; An empty count of headers is written between the styles and the snips
  (check-true (< (bytes-length saved-without) (bytes-length saved))))
