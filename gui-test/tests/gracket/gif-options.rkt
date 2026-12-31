#lang racket/base
(require racket/class
         racket/gui/base
         racket/file
         mrlib/gif
         rackunit)

;; Check that write-animated-gif follows #:loop? and
;; #:disposal with and without a shared color table

(define (square color)
  (define b (make-bitmap 10 10))
  (define dc (new bitmap-dc% [bitmap b]))
  (send dc set-background color)
  (send dc clear)
  b)
(define bitmaps (list (square "red") (square "green")))

(define file (make-temporary-file "gif~a.gif"))
;; returns whether the image repeats and the disposal of each frame
(define (written one-at-a-time? loop? disposal)
  (delete-file file)
  (write-animated-gif bitmaps 10 file
                      #:one-at-a-time? one-at-a-time? #:loop? loop? #:disposal disposal)
  (define b (file->bytes file))
  (cons (regexp-match? #rx#"NETSCAPE2.0" b)
        (for/list ([m (regexp-match* #rx#"!\371\4(.)" b #:match-select cadr)])
          (bitwise-bit-field (bytes-ref m 0) 2 5))))

(for* ([one? (in-list '(#t #f))]
       [loop? (in-list '(#t #f))]
       [disposal (in-list '(any keep restore-bg restore-prev))]
       [code (in-value (cdr (assq disposal '((any . 0) (keep . 1) (restore-bg . 2) (restore-prev . 3)))))])
  (check-equal? (written one? loop? disposal)
                (list loop? code code)
                (format "~s" (list one? loop? disposal))))

;; the default is to repeat when there is a delay
(delete-file file)
(write-animated-gif bitmaps 10 file)
(check-true (regexp-match? #rx#"NETSCAPE2.0" (file->bytes file)))
(delete-file file)
