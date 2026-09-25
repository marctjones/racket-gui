#lang racket
;; The first example of the racket/gui guide, with only the require changed.
(require racket/gui)

(define frame (new frame% [label "Example"] [width 300] [height 200]))
(define msg (new message% [parent frame] [label "No events so far..."]))
(new button% [parent frame] [label "Click Me"]
     [callback (lambda (button event) (send msg set-label "Button click"))])
(define panel (new horizontal-panel% [parent frame]))
(new button% [parent panel] [label "Left"]
     [callback (lambda (button event) (send msg set-label "Left click"))])
(new button% [parent panel] [label "Right"]
     [callback (lambda (button event) (send msg set-label "Right click"))])
(send frame show #t)
