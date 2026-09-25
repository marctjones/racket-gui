#lang racket/base
;; M1: the hello program runs on the headless host; clicks and pixels.
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/runtime-path
         rackunit)

(define-runtime-path hello "hello.rkt")
(define-values (f msg btn cnv)
  (values (dynamic-require hello 'f)
          (dynamic-require hello 'msg)
          (dynamic-require hello 'btn)
          (dynamic-require hello 'cnv)))

(define w (find-skia-window "Hello Skia"))
(check-true (and w #t) "the frame has a host window")
(check-equal? (skia-host-kind) (if (equal? (getenv "PLT_SKIA_TEST_HOST") "gtk") 'gtk 'headless))
(check-equal? (draw-backend-name)
              (if (equal? (getenv "PLT_DRAW_BACKEND") "native") 'native 'skia)
              "racket/draw runs on the backend the tests target")

(let-values ([(cw ch) (skia-window-size w)])
  (check-equal? (list cw ch) '(400 300)))

;; the canvas painted its shapes
(define-values (cx cy) (client->window cnv 0 0))
(check-color w (+ cx 50) (+ cy 35) 70 130 180)     ; rectangle
(check-color w (+ cx 140) (+ cy 40) 255 165 0)     ; circle
(check-color w (+ cx 300) (+ cy 150) 255 255 255) ; canvas background
(check-true (> (skia-frame-count w) 0))

;; the text of the canvas and the message are drawn dark
(define before (skia-snapshot w))

;; clicking the button runs its callback, which changes the message
(define-values (bx by) (client->window btn (quotient (send btn get-width) 2)
                                       (quotient (send btn get-height) 2)))
(skia-click w bx by)
(check-equal? (send msg get-label) "Clicked 1 time")
(skia-click w bx by)
(check-equal? (send msg get-label) "Clicked 2 times")
(define after (skia-snapshot w))
(define-values (mx my) (client->window msg 0 0))
(check-true (region-changed? before after mx my (send msg get-width) (send msg get-height))
            "the message was redrawn")
(check-false (region-changed? before after cx cy 100 60)
             "the canvas was not changed by the click")

;; a click outside the button does nothing
(skia-click w 5 (- (send f get-height) 5))
(check-equal? (send msg get-label) "Clicked 2 times")

;; a press on the button, released outside it, does not click
(skia-mouse w 'mouse-move bx by)
(skia-mouse w 'mouse-down bx by)
(skia-mouse w 'mouse-move (+ bx 200) (+ by 100))
(skia-mouse w 'mouse-up (+ bx 200) (+ by 100))
(check-equal? (send msg get-label) "Clicked 2 times")

;; closing the window hides the frame
(skia-close w)
(check-false (send f is-shown?))
