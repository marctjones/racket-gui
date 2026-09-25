#lang racket/base
;; M2: samples/form.rkt (text field, choice, radio box, group box, check
;; boxes, list box, tab panel, slider, gauge, menu bar, message box) driven by
;; scripted input on the headless host.
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/runtime-path
         rackunit)

(define-runtime-path form "samples/form.rkt")
(define es (run-program form))
(define f (car (top-level-frames es)))
(define w (find-skia-window "Order form"))
(check-true (and w #t))

(define name-field (find-area f (labelled text-field% "Name")))
(define country (find-area f (labelled choice% "Country")))
(define plan (find-area f (labelled radio-box% "Plan")))
(define gift (find-area f (labelled check-box% "Gift wrap")))
(define news (find-area f (labelled check-box% "Newsletter")))
(define items (find-area f (labelled list-box% "Products")))
(define tabs (find-area f (lambda (a) (is-a? a tab-panel%))))
(define status (find-area f (labelled message% "Ready")))
(define order (find-area f (labelled button% "Order")))
(check-true (andmap (lambda (x) (and x #t)) (list name-field country plan gift news items tabs status order)))

;; Order uses the name field
(click-area w order)
(check-equal? (send status get-label) "Ordered for Ada Lovelace")

;; check boxes toggle on click
(check-false (send gift get-value))
(click-area w gift)
(check-true (send gift get-value))
(click-area w news)
(check-false (send news get-value))

;; radio box: click the third choice
(check-equal? (send plan get-selection) 1)
;; (area positions are those of the control, right of its label; click on the item's text)
(click-area w plan 40 (quotient (* 5 (send plan get-height)) 6))
(check-equal? (send plan get-selection) 2)

;; choice: open the list and pick "Japan"
(check-equal? (send country get-string-selection) "Sweden")
(click-area w country)
(let-values ([(ox oy) (client->window country 0 0)])
  ;; the list opens over the choice, its first item where the choice is
  (skia-click w (+ ox 30) (+ oy (quotient (send country get-height) 2) (* 3 28))))
(check-equal? (send country get-string-selection) "Japan")

;; list box: click the third row; keys move the selection
(check-equal? (send items get-string-selection) "Gadget")
(let* ([row-h (let-values ([(w h d a) (send (make-object bitmap-dc% (make-bitmap 1 1)) get-text-extent "Xy" normal-control-font #t)])
                (+ (inexact->exact (ceiling h)) 8))])
  (click-area w items 40 (+ 1 (* 2 row-h) (quotient row-h 2))))
(check-equal? (send items get-string-selection) "Gizmo")
(skia-key w 'down)
(check-equal? (send items get-string-selection) "Doohickey")

;; typing into the name field, then Order
(define-values (nx ny) (client->window name-field (- (send name-field get-width) 20) (quotient (send name-field get-height) 2)))
(skia-click w nx ny)
(skia-key w #\a #:mods (list (if (eq? (system-type) 'macosx) 'meta 'control)))
(skia-type w "Grace")
(click-area w order)
(check-equal? (send status get-label) "Ordered for Grace")

;; the menu bar is drawn at the top of the window, above the client area
(define-values (cx cy) (client->window tabs 0 0))
(check-true (> cy 20) "client area is below the menu bar")
;; File > New clears the name
(skia-click w 20 15)
(skia-click w 40 (+ 30 4 14))
(check-equal? (send name-field get-value) "")
;; the New shortcut (Cmd/Ctl-N) works through the menu keymap
(send name-field set-value "x")
(skia-key w #\n #:mods (list (if (eq? (system-type) 'macosx) 'meta 'control)))
(check-equal? (send name-field get-value) "")

;; tabs: switch to the Options page; the slider drives the gauge
(define-values (tx ty) (client->window tabs 110 -16))
(skia-click w tx ty)
(check-equal? (send tabs get-selection) 1)
(define qty (find-area f (labelled slider% "Quantity")))
(define gauge (find-area f (labelled gauge% "Fill")))
(check-true (and qty gauge (send qty is-shown?)) "the options page is shown")
(check-equal? (send qty get-value) 4)
(click-area w qty (- (send qty get-width) 60))
(check-true (> (send qty get-value) 10) "clicking right on the track moves the slider up")
(check-equal? (send gauge get-value) (send qty get-value))

;; Help > About opens a modal message box
(skia-click w 70 15)
(skia-click w 90 (+ 30 4 14))
(define dlg-w (find-skia-window "About"))
(check-true (and dlg-w #t) "the message box is shown")
(define dlg (for/first ([t (in-list (top-level-frames es))] #:when (is-a? t dialog%)) t))
(check-true (and dlg (send dlg is-shown?)))
;; while it is open, the frame does not take clicks
(click-area w order)
(check-equal? (send status get-label) "Ordered for Grace")
;; OK closes it
(define ok (find-area dlg (labelled button% "OK")))
(click-area dlg-w ok)
(check-false (send dlg is-shown?))
(click-area w (find-area f (labelled button% "Order")))
(check-equal? (send status get-label) "Ordered for ")

;; Cancel closes the frame
(click-area w (find-area f (labelled button% "Cancel")))
(check-false (send f is-shown?))
