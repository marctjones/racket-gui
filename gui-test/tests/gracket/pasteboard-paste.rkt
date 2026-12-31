#lang racket/gui
(require rackunit)

;; Check that pasted snips go in front of the others, in the same order as
;; when copied, selected and centered

(define (snips pb)
  (let loop ([s (send pb find-first-snip)])
    (if s (cons s (loop (send s next))) '())))
(define (texts pb)
  (for/list ([s (snips pb)]) (send s get-text 0 (send s get-count))))
(define (selected pb)
  (for/list ([s (snips pb)] #:when (send pb is-selected? s))
    (send s get-text 0 (send s get-count))))

(define f (new frame% [label "Paste"]))
(define pb (new pasteboard%))
(define c (new editor-canvas% [parent f] [editor pb] [min-width 400] [min-height 300]))
(send f reflow-container)

(define (reset)
  (send pb erase)
  (for ([text '("a" "b" "c")] [i (in-naturals)])
    (send pb insert (make-object string-snip% text) #f (* 20 i) (* 20 i))))

(define (check what)
  (check-equal? (texts pb) '("b" "c" "a" "b" "c") what)
  (check-equal? (selected pb) '("b" "c") what)
  (define-values (left top right bottom)
    (for/fold ([l +inf.0] [t +inf.0] [r -inf.0] [b -inf.0]) ([s (snips pb)] [i 2])
      (define-values (x1 y1 x2 y2) (values (box 0) (box 0) (box 0) (box 0)))
      (send pb get-snip-location s x1 y1)
      (send pb get-snip-location s x2 y2 #t)
      (values (min l (unbox x1)) (min t (unbox y1)) (max r (unbox x2)) (max b (unbox y2)))))
  (define-values (cx cy) (send pb get-center))
  (check-= (/ (+ left right) 2) cx 0.01 what)
  (check-= (/ (+ top bottom) 2) cy 0.01 what))

(reset)
(for ([s (cdr (snips pb))]) (send pb add-selected s))
(send pb copy)
(send pb paste)
(check "paste in the same program")

;; The data that another program would get
(define data (send the-clipboard get-clipboard-data "WXME" 0))
(send the-clipboard set-clipboard-client
      (new (class clipboard-client%
             (super-new)
             (inherit add-type)
             (add-type "WXME")
             (define/override (get-data type) data)))
      0)
(reset)
(send pb paste)
(check "paste from another program")

;; Into an empty pasteboard
(send pb erase)
(send pb paste)
(check-equal? (texts pb) '("b" "c"))
(check-equal? (selected pb) '("b" "c"))
