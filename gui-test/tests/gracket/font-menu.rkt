#lang racket/gui
(require rackunit)

;; Check that each item of the menus "Bigger" and "Smaller" does what its
;; label says

(define f (new frame% [label "Font"]))
(define t (new text%))
(define c (new editor-canvas% [parent f] [editor t]))
(define mb (new menu-bar% [parent f]))
(define menu (new menu% [parent mb] [label "Font"]))
(append-editor-font-menu-items menu)
(send f show #t)
(send c focus)
(sleep/yield 0.3)
(send t insert "x")

(define (sub menu label)
  (for/first ([i (send menu get-items)]
              #:when (and (is-a? i labelled-menu-item<%>)
                          (equal? label (send i get-plain-label))))
    i))
(define (size) (send (send (send t find-first-snip) get-style) get-size))

(define tested
  (for*/sum ([name '("Bigger" "Smaller")]
             [i (send (sub (sub menu "Size") name) get-items)]
             #:when (is-a? i selectable-menu-item<%>))
    (define label (send i get-plain-label))
    (send t select-all)
    (send t change-style (send (new style-delta%) set-delta 'change-size 40))
    (define n (string->number (substring label 1)))
    ;; in the canvas that has the focus
    (send t set-caret-owner #f 'global)
    (send i command (new control-event% [event-type 'menu]))
    ;; sizes are whole numbers
    (check-= (size)
                  (case (string-ref label 0)
                    [(#\+) (+ 40 n)] [(#\-) (- 40 n)] [(#\x) (* 40 n)] [(#\/) (/ 40 n)])
                  0.5
                  label)
    1))
(check-equal? tested 20)
(check-equal? (length (remove-duplicates
                       (for/list ([i (send (sub (sub menu "Size") "Smaller") get-items)]
                                  #:when (is-a? i selectable-menu-item<%>))
                         (send i get-plain-label))))
              10)
(send f show #f)
