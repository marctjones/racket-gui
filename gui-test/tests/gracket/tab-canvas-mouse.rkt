#lang racket/gui
(require rackunit
         mred/private/wxtabcanvas
         mred/private/wx)

;; Check the scroll position and the "+" button of the tab panel that Racket
;; draws itself

;; The internal canvas that draws the tabs, to send mouse events to it
(define (tab-canvas tp)
  (for/first ([c (send (mred->wx tp) get-children)] #:when (is-a? c wx-tab-canvas%)) c))
(define (mouse c type x left?)
  (send c on-event (new mouse-event% [event-type type] [x x] [y 5] [left-down left?])))

(define f (new frame% [label "Tabs"] [width 300] [height 100]))
(define new-requests 0)
(define (make choices)
  (new (class tab-panel%
         (super-new)
         (define/override (on-new-request) (set! new-requests (add1 new-requests))))
       [parent f] [choices choices] [style '(no-border flat-portable new-button)]))

(let ()
  (define tp (make '("a" "b")))
  (send f show #t)
  (sleep/yield 0.3)
  (define c (tab-canvas tp))
  (define w (send tp get-width))
  ;; Find the button by trying each place
  (define (click down-x up-x)
    (set! new-requests 0)
    (mouse c 'enter down-x #f)
    (mouse c 'left-down down-x #t)
    (mouse c 'motion up-x #t)
    (mouse c 'left-up up-x #f)
    new-requests)
  (define button-x (for/first ([x (in-range 0 w 3)] #:when (= 1 (click x x))) x))
  (check-true (and button-x #t))
  (check-equal? (click 5 button-x) 0 "pressed elsewhere, released over the button")
  (check-equal? (click button-x 5) 0 "pressed on the button, released elsewhere")
  (send f delete-child tp))

(let ()
  (define tp (make (for/list ([i 30]) (format "tab ~a" i))))
  (send f reflow-container)
  (sleep/yield 0.3)
  (define c (tab-canvas tp))
  (define (picture)
    (define bm (make-screen-bitmap (send tp get-width) 20))
    (define dc (new bitmap-dc% [bitmap bm]))
    dc)
  ;; To the end, then remove most tabs
  (send c on-char (new key-event% [key-code 'wheel-right]))
  (for ([i 500]) (send c on-char (new key-event% [key-code 'wheel-right])))
  (sleep/yield 0.3)
  ;; the tab under the right edge is the last one
  (for ([i 20]) (send tp delete 0))
  (sleep/yield 0.3)
  (define w (send tp get-width))
  (send tp set-selection 0)
  ;; a click near the right edge, left of the arrow, hits a tab if there's no gap
  (mouse c 'enter (- w 60) #f)
  (mouse c 'left-down (- w 60) #t)
  (mouse c 'left-up (- w 60) #f)
  (check-true (> (send tp get-selection) 0) "no empty space at the end"))
(send f show #f)
