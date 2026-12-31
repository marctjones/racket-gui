#lang racket/base
(require racket/class
         racket/gui/base
         framework
         simple-tree-text-markup/construct
         rackunit)

;; Check details of text ports, searching, the overview and single panels

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

;; ---- text ports
(define (port-text) (new (text:ports-mixin (text:wide-snip-mixin text:basic%))))
(define (write-out t what)
  (define o (send t get-out-port))
  (if (string? what) (write-string what o) (write-special what o))
  (flush-output o)
  (sleep/yield 0.1))

;; output doesn't change whether edits are allowed
(for ([allow? (in-list '(#t #f))])
  (define t (port-text))
  (send t set-allow-edits allow?)
  (write-out t "one\n")
  (check-equal? (send t get-allow-edits) allow?))

;; markup looks the same wherever the caret is
(define (markup-with-caret-at pos)
  (define t (port-text))
  (write-out t "one\n")
  (send t set-position pos)
  (write-out t (vertical "a" "b"))
  (send t get-text))
(check-equal? (markup-with-caret-at 4) "one\na\nb")
(check-equal? (markup-with-caret-at 2) "one\na\nb")

;; ---- all-string-snips?
(let ([t (new (text:all-string-snips-mixin text%))])
  (send t insert (make-string 50 #\a))
  (check-true (send t all-string-snips?))
  (send t insert (new snip%))
  (check-false (send t all-string-snips?))
  (send t delete 50 51)
  (check-true (send t all-string-snips?)))

;; ---- overview
(preferences:set 'framework:show-delegate? #t)
(let ([f (new frame:delegate% [width 300] [height 300])])
  (send f show-delegated-text)
  (define t (send f get-editor))
  (send f set-delegated-text t)
  (check-not-exn (lambda () (send f set-delegated-text #f)))
  (check-false (send t get-delegate))
  (check-not-exn (lambda () (send f set-delegated-text t)))
  (check-pred object? (send t get-delegate)))

;; ---- searching
(let ([f (new frame:searchable% [width 300] [height 300])])
  (check-not-exn (lambda () (send f set-replace-visible? #t))))
(let ([f (new frame:searchable% [width 300] [height 300])])
  (define t (send f get-editor))
  (send t insert "abc")
  (send f set-text-to-search t)
  (send f unhide-search #f)
  (check-not-exn (lambda () (send f replace-all)))
  (check-false (send t in-edit-sequence?))
  (check-equal? (send t get-text) "abc"))

;; ---- single panels
(let ()
  (define f (new frame% [label "single"]))
  (define p (new panel:single% [parent f]))
  (define a (new panel% [parent p]))
  (define b (new panel% [parent p]))
  (send f show #t)
  (sleep/yield 0.1)
  (check-eq? (send p active-child) a)
  (send p delete-child b)
  (send p delete-child a)
  (check-false (send p active-child))
  (define c (new panel% [parent p]))
  (define d (new panel% [parent p]))
  (check-eq? (send p active-child) c)
  (check-true (send c is-shown?))
  (check-false (send d is-shown?))
  (send p active-child d)
  (check-true (send d is-shown?))
  (check-false (send c is-shown?))
  ;; deleted and added again
  (send p delete-child d)
  (send p add-child d)
  (check-eq? (send p active-child) d)
  (check-true (send d is-shown?))
  (send f show #f))
(exit)
