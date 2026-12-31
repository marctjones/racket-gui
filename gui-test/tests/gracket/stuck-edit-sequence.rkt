#lang racket/base
(require racket/class
         racket/gui/base
         racket/list
         framework
         rackunit)

;; Check that some keyboard commands don't fail
;; and don't leave the editor in an edit sequence

(define (call name text start [end start])
  (define t (new text:keymap%))
  (send t insert text)
  (send t set-position start end)
  (check-not-exn (lambda () (send (send t get-keymap) call-function name t (new key-event%) #t))
                 (format "~a, ~s, ~a" name text start))
  (check-false (send t in-edit-sequence?) (format "~a, ~s, ~a" name text start))
  (list (send t get-text) (send t get-start-position)))

(check-equal? (call "transpose-chars" "a" 1) '("a" 1))
(check-equal? (call "transpose-chars" "a\nb" 1) '("a\nb" 1))
(check-equal? (call "transpose-chars" "" 0) '("" 0))
(check-equal? (call "transpose-chars" "ab" 0) '("ab" 0))
(check-equal? (call "transpose-chars" "ab" 1) '("ba" 2))
(check-equal? (call "transpose-chars" "ab" 2) '("ba" 2))
(check-equal? (call "transpose-chars" "abc" 1) '("bac" 2))

;; An image is moved, not replaced by the text "."
(define with-image (new text:keymap%))
(send with-image insert "ab")
(send with-image insert (make-object image-snip% (make-bitmap 5 5)) 1)
(send with-image set-position 1)
(send (send with-image get-keymap) call-function
      "transpose-chars" with-image (new key-event%) #t)
(check-pred (lambda (s) (is-a? s image-snip%)) (send with-image find-first-snip))
(check-equal? (send with-image get-text 1 3) "ab")

(define (lines . l) (apply string-append l))
(define box (lines "╔═╗\n"
                   "║ ║\n"
                   "╚═╝\n"))
;; Just after the right edge
(check-equal? (call "widen-unicode-ascii-art-box" "╔═╗" 3) '("╔═╗" 3))
(check-equal? (car (call "widen-unicode-ascii-art-box" box 3)) box)
;; On the box
(check-equal? (call "widen-unicode-ascii-art-box" box 1)
              (list (lines "╔══╗\n"
                           "║  ║\n"
                           "╚══╝\n")
                    2))
;; A line in the middle is too short
(check-equal? (car (call "widen-unicode-ascii-art-box"
                         (lines "╔═══╗\n"
                                "║\n"
                                "╚═══╝\n")
                         2))
              (lines "╔════╗\n"
                     "║\n"
                     "╚════╝\n"))

;; Every command on box art, with random damage
(random-seed 348)
(for* ([i (in-range 1500)])
  (define text
    (list->string
     (for/list ([c (in-string (first (shuffle (list box "╔═╦═╗\n║ ║ ║\n╠═╬═╣\n║ ║ ║\n╚═╩═╝\n"))))]
                #:unless (zero? (random 8)))
       c)))
  (define name (first (shuffle '("transpose-chars"
                                 "widen-unicode-ascii-art-box"
                                 "heighten-unicode-ascii-art-box"
                                 "center-in-unicode-ascii-art-box"
                                 "normalize-unicode-ascii-art-box"))))
  (call name text (random (add1 (string-length text)))))
