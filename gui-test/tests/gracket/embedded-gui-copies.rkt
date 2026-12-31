#lang racket/base
(require racket/class
         racket/gui/base
         embedded-gui
         (prefix-in mrlib: mrlib/private/aligned-pasteboard/stretchable-editor-snip)
         rackunit)

;; ----------------------------------------
;; A copy of a cue-text% keeps what the user typed

(define (focus t) (send t on-focus #t))
(define typed (new cue-text% [cue-text "Name"]))
(check-equal? (send typed get-text) "Name")
(focus typed)
(check-equal? (send typed get-text) "")
(send typed insert "Alice")
(define typed-copy (send typed copy-self))
(focus typed-copy)
(check-equal? (send typed-copy get-text) "Alice")

;; and a copy that still shows the cue text drops it
(define cue-copy (send (new cue-text% [cue-text "Name"]) copy-self))
(check-equal? (send cue-copy get-text) "Name")
(focus cue-copy)
(check-equal? (send cue-copy get-text) "")

;; ----------------------------------------
;; The minimum size of a stretchable-editor-snip% has the right margins

(define dc (new bitmap-dc% [bitmap (make-bitmap 10 10)]))
(define (min-size class% left top right bottom)
  (define t (new text%))
  (send t insert "some text")
  (define s (new class% [editor t] [left-margin left] [top-margin top]
                 [right-margin right] [bottom-margin bottom]))
  (define outer (new pasteboard%))
  (define canvas (new editor-canvas% [parent (new frame% [label "f"])] [editor outer]))
  (send outer insert s)
  (send s get-extent dc 0 0 (box 0) (box 0) #f #f #f #f)
  (list (send s get-aligned-min-width) (send s get-aligned-min-height)))

(for ([class% (in-list (list stretchable-editor-snip%
                             mrlib:stretchable-editor-snip%))])
  (define plain (min-size class% 0 0 0 0))
  (define (extra . margins)
    (map inexact->exact (map - (apply min-size class% margins) plain)))
  (check-equal? (extra 1 0 0 0) '(1 0))
  (check-equal? (extra 0 1 0 0) '(0 1))
  (check-equal? (extra 0 0 1 0) '(1 0))
  (check-equal? (extra 0 0 0 1) '(0 1))
  (check-equal? (extra 1 10 100 1000) '(101 1010)))

;; ----------------------------------------
;; A label can be saved and loaded

(define labels '("Call" "Expected" "λ"))
(define label% (fixed-width-label-snip labels))
(define other-label% (fixed-width-label-snip '("One" "Two")))

(define (save-and-load . snips)
  (define t (new text%))
  (for ([s (in-list snips)]) (send t insert s (send t last-position)))
  (define out (open-output-bytes))
  (send t save-port out 'standard)
  (define t2 (new text%))
  (send t2 insert-port (open-input-bytes (get-output-bytes out)))
  (let loop ([s (send t2 find-first-snip)])
    (if s (cons s (loop (send s next))) '())))

(define loaded
  (save-and-load (new label% [label "Expected"])
                 (new other-label% [label "Two"])
                 (new label% [label "λ"])))
(check-equal? (length loaded) 3)
(check-equal? (for/list ([s (in-list loaded)] [c% (in-list (list label% other-label% label%))])
                (and (is-a? s c%) (get-field label s)))
              '("Expected" "Two" "λ"))
