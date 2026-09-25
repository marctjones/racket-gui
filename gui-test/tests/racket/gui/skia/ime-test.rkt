#lang racket/base
;; Composition (input methods, dead keys): marked text from the host is shown at the caret
;; of the focused editor without changing the editor; committed text is inserted; the frame
;; stays consistent (equal to a full redraw) throughout.
(require "harness.rkt"
         racket/class
         racket/gui/base
         (only-in mred/private/wx/skia/host hevent)
         rackunit)

(define f (new frame% [label "IME"] [width 400] [height 300]))
(define tf (new text-field% [parent f] [label "Name"]))
(define ec (new editor-canvas% [parent f]))
(define t (new text%))
(send ec set-editor t)
(send t insert "caret here: ")
(send f show #t)
(define w (find-skia-window "IME"))
(pump-events)
(define-values (ex ey) (client->window ec 60 10))
(skia-click w ex ey)
(send t set-position (send t last-position))
(pump-events)

(define (inject kind #:text [text #f] #:start [start 0] #:len [len 0])
  (send w inject (hevent kind start len #f null null #f #f text 0 0 0 (current-milliseconds)))
  (pump-events))
(define surface (send w get-owner))

(define before (skia-snapshot w))
;; an input method composes: marked text appears, the editor is unchanged
(inject 'marked #:text "に" #:start 1)
(check-equal? (send surface get-marked-text) "に")
(check-equal? (send t get-text) "caret here: ")
(define-values (cx cy) (client->window ec 0 0))
(check-true (region-changed? before (skia-snapshot w) cx cy (send ec get-width) (send ec get-height))
            "the marked text is drawn in the editor canvas")
(check-true (skia-full-render-matches? w))
(inject 'marked #:text "にほん" #:start 0 #:len 3)
(check-equal? (send surface get-marked-text) "にほん")
;; the conversion is committed: inserted as text, the marked text goes away
(inject 'text #:text "日本")
(check-equal? (send t get-text) "caret here: 日本")
(check-equal? (send surface get-marked-text) "")
(check-true (skia-full-render-matches? w) "no leftover marked text")
;; a dead key: the accent is marked, the next letter commits the composed character
(inject 'marked #:text "´" #:start 1)
(check-equal? (send surface get-marked-text) "´")
(inject 'text #:text "é")
(check-equal? (send t get-text) "caret here: 日本é")
;; a cancelled composition (Escape in the IME): marked text cleared, nothing inserted
(inject 'marked #:text "abc" #:start 3)
(inject 'marked #:text "")
(check-equal? (send t get-text) "caret here: 日本é")
(check-true (skia-full-render-matches? w))
;; in a text field
(define-values (fx fy) (client->window tf (- (send tf get-width) 20) 10))
(skia-click w fx fy)
(inject 'marked #:text "ü" #:start 1)
(inject 'text #:text "ü")
(check-equal? (send tf get-value) "ü")
(send f show #f)
