#lang racket/base
;; M2: text-field% (an editor-canvas% with a text%) on the skia platform:
;; focus, typing, selection with the keyboard and the mouse, clipboard,
;; Enter, and the pixels of the typed text.
(require "harness.rkt"
         racket/class
         racket/gui/base
         rackunit)

(define cmd (if (eq? (system-type) 'macosx) 'meta 'control))

(define events null)
(define f (new frame% [label "Text"] [width 320] [height 120]))
(define tf (new text-field% [parent f] [label "Name:"]
                [callback (lambda (t e) (set! events (cons (send e get-event-type) events)))]))
(define tf2 (new text-field% [parent f] [label "Other:"] [init-value "second"]))
(send f show #t)
(define w (find-skia-window "Text"))
(define ed (send tf get-editor))

(define-values (x0 y0) (client->window tf 0 0))
(define before (skia-snapshot w))

;; clicking in the field focuses it
;; the editor canvas is the right part of the text field (the label is on the left)
(define field-x (- (send tf get-width) 60))
(define field-y (quotient (send tf get-height) 2))
(define (focused) (send f get-focus-window))
(define-values (ex ey) (client->window tf field-x field-y))
(check-false (eq? (focused) tf))
(skia-click w ex ey)
(check-eq? (focused) tf "the text field has the focus")

;; typing
(skia-type w "hello")
(check-equal? (send tf get-value) "hello")
(check-equal? (length (filter (lambda (e) (eq? e 'text-field)) events)) 5 "one callback per insert")
(check-equal? (send ed get-start-position) 5)

;; the typed text was drawn in the field
(define after (skia-snapshot w))
(check-true (region-changed? before after x0 y0 (send tf get-width) (send tf get-height)))

;; backspace, arrows, shift selection
(skia-key w #\backspace)
(check-equal? (send tf get-value) "hell")
(skia-key w 'left)
(skia-key w 'left #:mods '(shift))
(skia-key w 'left #:mods '(shift))
(check-equal? (list (send ed get-start-position) (send ed get-end-position)) '(1 3))
(skia-type w "EY")
(check-equal? (send tf get-value) "hEYl")

;; select all, copy, paste
(skia-key w #\a #:mods (list cmd))
(check-equal? (list (send ed get-start-position) (send ed get-end-position)) '(0 4))
(skia-key w #\c #:mods (list cmd))
(check-equal? (send the-clipboard get-clipboard-string 0) "hEYl")
(skia-key w 'right)
(skia-key w #\v #:mods (list cmd))
(check-equal? (send tf get-value) "hEYlhEYl")
;; cut
(skia-key w #\a #:mods (list cmd))
(skia-key w #\x #:mods (list cmd))
(check-equal? (send tf get-value) "")
(check-equal? (send the-clipboard get-clipboard-string 0) "hEYlhEYl")

;; text put on the clipboard by the program can be pasted
(send the-clipboard set-clipboard-string "from clip" 0)
(skia-key w #\v #:mods (list cmd))
(check-equal? (send tf get-value) "from clip")

;; Enter sends text-field-enter
(set! events null)
(skia-key w #\return)
(check-equal? events '(text-field-enter))

;; mouse selection: drag across the text
;; press right of the text (inside the field) and drag past its left edge
(define-values (tx ty) (client->window tf (- (send tf get-width) 10) field-y))
(skia-mouse w 'mouse-move tx ty)
(skia-mouse w 'mouse-down tx ty)
(skia-mouse w 'mouse-move (- tx 400) ty)
(skia-mouse w 'mouse-up (- tx 400) ty)
(check-equal? (list (send ed get-start-position) (send ed get-end-position)) '(0 9)
              "dragging selects the text")

;; Tab moves to the next field and selects its text
(skia-key w #\tab)

(check-equal? (send (send tf2 get-editor) get-end-position) 6)
(check-eq? (focused) tf2 "Tab moved the focus to the second field")

(skia-close w)
