#lang racket/base
(require racket/class
         racket/gui/base
         mrlib/hierlist
         rackunit)

;; Check the selection of a hierarchical list after items are deleted

(define f (new frame% [label "list"] [width 300] [height 300]))
(define h (new hierarchical-list% [parent f]))
(send f show #t)
(define (add-item to name)
  (define i (send to new-item))
  (send (send i get-editor) insert name)
  i)
(define (add-list to name)
  (define l (send to new-list))
  (send (send l get-editor) insert name)
  (send l open)
  l)

;; the selected item itself
(define first-item (add-item h "first"))
(define item (add-item h "item"))
(send item select #t)
(check-eq? (send h get-selected) item)
(check-true (send item is-selected?))
(send h delete-item item)
(check-false (send h get-selected))
(check-false (send item is-selected?))

;; an item inside the deleted one
(define outer (add-list h "outer"))
(define inner (add-list outer "inner"))
(define deep (add-item inner "deep"))
(send deep select #t)
(check-eq? (send h get-selected) deep)
(send h delete-item outer)
(check-false (send h get-selected))
(check-false (send deep is-selected?))

;; other items stay selected
(define l1 (add-list h "one"))
(define l2 (add-list h "two"))
(define in1 (add-item l1 "in one"))
(define in2 (add-item l2 "in two"))
(send in1 select #t)
(send h delete-item l2)
(check-eq? (send h get-selected) in1)
(check-true (send in1 is-selected?))
(define sibling (add-item l1 "sibling"))
(send l1 delete-item sibling)
(check-eq? (send h get-selected) in1)
(send l1 select #t)
(send l1 delete-item in1)
(check-eq? (send h get-selected) l1)

;; the keyboard still works after a deletion
(send h delete-item l1)
(check-false (send h get-selected))
(void (send h select-next))
(check-not-exn (lambda () (send h select-out) (send h select-in) (send h select-prev)))
(send f show #f)
(exit)
