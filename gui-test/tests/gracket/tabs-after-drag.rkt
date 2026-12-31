#lang racket/gui
(require rackunit
         (only-in mred/private/wxpanel do-on-choice-reorder))

;; Check changes to the tabs between a drag and the call of `on-reorder`,
;; when the old numbers are still in use

(define f (new frame% [label "Tabs"]))
(define (make)
  (define tp (new tab-panel% [parent f] [choices '("a" "b" "c")] [style '(can-reorder)]))
  ;; what the drag of the first tab to the end calls
  (send tp do-on-choice-reorder '(1 2 0))
  tp)
(define (labels tp)
  (for/list ([i (send tp get-number)]) (send tp get-item-label i)))

(check-equal? (labels (make)) '("a" "b" "c"))

(let ([tp (make)])
  (send tp append "d")
  (check-equal? (labels tp) '("a" "b" "c" "d"))
  (yield (system-idle-evt))
  (check-equal? (labels tp) '("b" "c" "a" "d")))

(let ([tp (make)])
  (send tp set-item-label 0 "A")
  (check-equal? (labels tp) '("A" "b" "c"))
  (yield (system-idle-evt))
  (check-equal? (labels tp) '("b" "c" "A")))

(let ([tp (make)])
  (send tp delete 0)
  (check-equal? (labels tp) '("b" "c"))
  (yield (system-idle-evt))
  (check-equal? (labels tp) '("b" "c")))

(let ([tp (make)])
  (send tp delete 1)
  (check-equal? (labels tp) '("a" "c"))
  (yield (system-idle-evt))
  (check-equal? (labels tp) '("c" "a")))
