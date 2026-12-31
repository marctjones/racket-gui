#lang racket/base
(require racket/class
         racket/gui/base
         framework
         rackunit)

;; Check the status line, the callbacks for saving preferences,
;; the monitor that a frame belongs to and right-aligned messages

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

(define (try-require name)
  (with-handlers ([exn:fail? (lambda (x) #f)])
    (dynamic-require 'framework/private/closest-monitor name)))

(define find-closest-monitor (try-require 'find-closest-monitor))
(define (closest x y monitors)
  (and find-closest-monitor
       (call-with-values (lambda () (find-closest-monitor x y monitors)) list)))

;; the insets of a monitor are the negated coordinates of its corner
(define main '(0 0 1920 1080))
(define left '(1920 0 1920 1080))
(define right '(-1920 0 1920 1080))
(define above '(0 1080 1920 1080))
(check-equal? (closest 100 100 (list main left right)) '(0 100 100))
(check-equal? (closest -1800 100 (list main left right)) '(1 120 100))
(check-equal? (closest -100 100 (list main left right)) '(1 1820 100))
(check-equal? (closest 2000 100 (list main left right)) '(2 80 100))
(check-equal? (closest 1900 1000 (list main left right)) '(0 1900 1000))
(check-equal? (closest 100 -300 (list main above)) '(1 100 780))
(check-equal? (closest 100 -300 (list main #f above)) '(2 100 780))
;; not on any monitor
(check-equal? (closest -50 -50 (list main right)) '(0 -50 -50))
(check-equal? (closest 2500 1500 (list main right)) '(1 580 1500))

;; the status line changes in the frame's eventspace
(define status-frame% (frame:status-line-mixin frame:basic%))
(define frame-eventspace (make-eventspace))

(define sf
  (parameterize ([current-eventspace frame-eventspace])
    (new (class status-frame%
           (define/override (open-status-line id)
             (super open-status-line id))
           (super-new))
         [label "status"])))

(define (label-changes-in)
  ;; block the frame's eventspace; the status line can't change meanwhile
  (define go (make-semaphore))
  (parameterize ([current-eventspace frame-eventspace])
    (queue-callback (lambda () (semaphore-wait go))))
  (send sf open-status-line 'test)
  (send sf update-status-line 'test "message")
  (sleep/yield 0.3)
  (define (count w)
    (for/sum ([c (in-list (send w get-children))])
      (cond
        [(is-a? c message%) (if (equal? (send c get-label) "message") 1 0)]
        [(is-a? c area-container<%>) (count c)]
        [else 0])))
  (define while-blocked (count sf))
  (semaphore-post go)
  (sleep/yield 0.3)
  (list while-blocked (count sf)))
(check-equal? (label-changes-in) '(0 1))

;; a closed frame doesn't stay in the list of save callbacks
(define (save-callbacks-left show-status-line?)
  (preferences:set 'framework:show-status-line show-status-line?)
  (define f (new frame:info% [label "info"]))
  (define w (make-weak-box f))
  (preferences:set 'framework:show-status-line #t)
  (preferences:set 'framework:show-status-line #f)
  (preferences:set 'framework:show-status-line #t)
  (send f on-close)
  (send (group:get-the-frame-group) remove-frame f)
  (set! f #f)
  (sleep/yield 0.2)
  w)
(define boxes (for*/list ([i 5] [show? '(#t #f)]) (cons show? (save-callbacks-left show?))))
(for ([i 4]) (collect-garbage) (sleep/yield 0.05))
(define (kept show?)
  (for/sum ([b (in-list boxes)] #:when (eq? show? (car b)))
    (if (weak-box-value (cdr b)) 1 0)))
;; the last one can still be reachable from elsewhere
(check <= (kept #t) 1)
(check <= (kept #f) 1)

;; right-aligned text is inside the canvas
(define mf (new frame% [label "message"] [width 300] [height 100]))
(define m (new editor:font-size-message% [parent mf] [message "MMMM"] [text-alignment 'right]))
(define bm (make-bitmap 300 60))
(define drawn-x #f)
(define rec-dc
  (new (class bitmap-dc%
         (define/override (draw-text s x y . more)
           (set! drawn-x x)
           (super draw-text s x y . more))
         (super-new [bitmap bm]))))
(define m2
  (new (class editor:font-size-message%
         (define/override (get-dc) rec-dc)
         (super-new))
       [parent mf] [message "MMMM"] [text-alignment 'right]))
(send mf show #t)
(sleep/yield 0.3)
(send m2 on-paint)
(define-values (cw ch) (send m2 get-client-size))
(define-values (tw th td ta) (send rec-dc get-text-extent "MMMM"))
(check-equal? drawn-x (- cw tw 2))
(send mf show #f)
(exit)
