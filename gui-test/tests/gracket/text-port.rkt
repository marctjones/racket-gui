#lang racket/base
;; `open-input-text-editor` must read the same characters and snips for any mixture of them, and must
;; not look at all of a long text before the first character is read.
(require racket/class
         racket/gui/base
         rackunit)

(define (make-image) (make-object image-snip% (make-object bitmap% 4 4)))

;; Makes an editor from a list of strings and 'image; each string gets its own style, so its own snip
(define (make-text parts)
  (define t (new text%))
  (send t begin-edit-sequence #f)
  (for ([part (in-list parts)] [i (in-naturals)])
    (define start (send t last-position))
    (send t insert (if (string? part) part (make-image)) start)
    (when (string? part)
      (send t change-style (make-object style-delta% 'change-size (+ 10 (modulo i 3)))
            start (send t last-position))))
  (send t end-edit-sequence)
  t)

;; Characters of the port, with 'special for each snip
(define (read-all in)
  (let loop ([l '()])
    (define c (read-char-or-special in))
    (cond [(eof-object? c) (reverse l)]
          [else (loop (cons (if (char? c) c 'special) l))])))

(define (expected t start end)
  (let loop ([snip (send t find-first-snip)] [pos 0])
    (cond
      [(or (not snip) (pos . >= . end)) '()]
      [else
       (define next (+ pos (send snip get-count)))
       (append (cond [(next . <= . start) '()]
                     [(is-a? snip string-snip%)
                      (string->list (send snip get-text (max 0 (- start pos)) (- (min next end) (max start pos))))]
                     [else '(special)])
               (loop (send snip next) next))])))

(random-seed 408)
(for ([i (in-range 60)])
  (define t (make-text (for/list ([j (in-range (random 40))])
                         (if (zero? (random (if (even? i) 5 30)))
                             'image
                             (make-string (add1 (random (if (zero? (random 4)) 3000 200)))
                                          (string-ref "ab\nλ" (random 4)))))))
  (define last (send t last-position))
  (define start (random (add1 last)))
  (define end (+ start (random (add1 (- last start)))))
  (for ([start (list 0 start)] [end (list last end)])
    (for ([lock? '(#f #t)])
      (check-equal? (read-all (open-input-text-editor t start end #:lock-while-reading? lock?))
                    (expected t start end))
      (check-false (send t is-locked?))
      (check-false (send t in-edit-sequence?)))))

;; A snip filter applies in all parts of a long text
(let ([t (make-text (list (make-string 9000 #\a) 'image (make-string 9000 #\b)))])
  (define in (open-input-text-editor t 0 'end (lambda (s) 'filtered)))
  (check-equal? (string-length (read-string 9000 in)) 9000)
  (check-equal? (read-char-or-special in) 'filtered)
  (check-equal? (read-string 10000 in) (make-string 9000 #\b)))

;; Opening a port and reading a little takes about as long for a long text as for a short one
(define (time-to-start words)
  (define t (make-text (for/list ([i (in-range words)]) "words\n")))
  (for/fold ([best +inf.0]) ([i 9])
    (define start (current-inexact-milliseconds))
    (for ([i 20])
      (read-char (open-input-text-editor t 0)))
    (min best (- (current-inexact-milliseconds) start))))
(let ([short (time-to-start 1000)] [long (time-to-start 40000)])
  (check-true (long . < . (* 3 short)) (format "short text: ~a ms, long text: ~a ms" short long)))
