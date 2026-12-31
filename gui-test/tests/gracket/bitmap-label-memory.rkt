#lang racket/base
(require racket/class
         racket/gui/base
         racket/port
         racket/string
         racket/system
         racket/os
         rackunit)

;; Check that bitmaps in labels don't stay in memory. The system's memory
;; counts, because the pixels are outside of Racket's.

(define (megabytes)
  (collect-garbage)
  (collect-garbage)
  (/ (string->number
      (string-trim
       (with-output-to-string
         (lambda () (system* "/bin/ps" "-o" "rss=" "-p" (number->string (getpid)))))))
     1024.0))

(when (eq? (system-type) 'macosx)
  (define f (new frame% [label "bitmaps"]))
  (define bitmaps
    (for/list ([color '("red" "blue")])
      (define bm (make-object bitmap% 1000 1000))
      (define dc (new bitmap-dc% [bitmap bm]))
      (send dc set-background color)
      (send dc clear)
      bm))
  (define m (new message% [parent f] [label (car bitmaps)]))
  (define (change times)
    (for ([i times])
      (send m set-label (list-ref bitmaps (modulo i 2)))
      (sleep/yield 0)))
  (change 20)
  (define before (megabytes))
  (change 100)
  (define after (megabytes))
  (printf "~a MB before, ~a MB after 100 changes\n" (round before) (round after))
  ;; 100 times 4 MB if they stay
  (check-true (< (- after before) 150)))
