#lang racket/gui
(require rackunit
         mred/private/wxtabcanvas
         mred/private/wx)

;; Check that the tab panel that Racket draws itself keeps its selection
;; when its tabs change, like the one of the operating system

;; The internal canvas that draws the tabs, to send mouse events to it
(define (tab-canvas tp)
  (for/first ([c (send (mred->wx tp) get-children)] #:when (is-a? c wx-tab-canvas%)) c))
(define (mouse c type x left?)
  (send c on-event (new mouse-event% [event-type type] [x x] [y 5] [left-down left?])))

(define f (new frame% [label "Tabs"] [width 600] [height 100]))
(define reordered #f)
(define (make choices [style '(no-border flat-portable can-reorder)])
  (new (class tab-panel%
         (super-new)
         (define/augment (on-reorder l) (set! reordered l)))
       [parent f] [choices choices] [style style]))

(for ([style '((no-border flat-portable can-reorder) ())])
  (define tp (make '("a" "b" "c") style))
  (define (state) (list (send tp get-number) (send tp get-selection)))
  (check-equal? (state) '(3 0) "new")
  (send tp set-selection 2)
  (send tp delete 0)
  (check-equal? (state) '(2 1) "a tab before the selected one is deleted")
  (check-equal? (send tp get-item-label 1) "c")
  (send tp delete 1)
  (check-equal? (state) '(1 0) "the selected tab is deleted")
  (send tp delete 0)
  (check-equal? (state) '(0 #f) "no tabs")
  (send tp append "x")
  (check-equal? (state) '(1 0) "first tab")
  (send tp append "y")
  (send tp set-selection 1)
  (send tp set '("q" "r"))
  (check-equal? (state) '(2 0) "set")
  (check-equal? (send (make '() style) get-selection) #f))

;; Drag the first tab to the end
(for ([c (send f get-children)]) (send f delete-child c))
(define tp (make '("a" "b" "c")))
(send f show #t)
(sleep/yield 0.3)
(let ([c (tab-canvas tp)])
  (define w (send f get-width))
  (mouse c 'enter 5 #f)
  (mouse c 'left-down 5 #t)
  (mouse c 'motion 100 #t)
  (mouse c 'motion (- w 40) #t)
  (mouse c 'left-up (- w 40) #f))
(sleep/yield 0.2)
(check-equal? reordered '(1 2 0))
(check-equal? (for/list ([i 3]) (send tp get-item-label i)) '("b" "c" "a"))
(check-equal? (send tp get-selection) 2)
(send f show #f)
