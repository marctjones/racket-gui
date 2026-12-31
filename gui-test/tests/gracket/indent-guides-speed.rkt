#lang racket/base
(require racket/class
         racket/gui/base
         framework
         framework/private/guide-struct
         data/skip-list
         rackunit)

;; Check that inserting a character in a text with indent guides doesn't
;; compute a position for each line, and that the guides are still right

(define locations 0)
(define counting%
  (class text:basic%
    (define/override (position-location . args)
      (set! locations (add1 locations))
      (super position-location . args))
    (super-new)))
(define guides% (text:indent-guides-mixin counting%))

(define f (new frame% [label "guides"] [width 400] [height 300]))
(define c (new editor-canvas% [parent f]))
(define (show t) (send c set-editor t))

(define (locations-for-insert lines)
  (define t (new guides%))
  (send t insert (apply string-append (for/list ([i lines]) "    (define x 1)\n")))
  (show t)
  (set! locations 0)
  (for ([i 5]) (send t insert #\a 10))
  locations)
(define few (locations-for-insert 50))
(define many (locations-for-insert 2000))
(check <= many (+ few 20))

;; the same guides, and the same drawing, as in a new editor with the same text
(define (all-guides t)
  (for/list ([p (in-list (skip-list->list (send t get-guides)))])
    (define g (cdr p))
    (list (car p) (guide-indent g) (guide-x g) (guide-guides g))))
(define (drawing t from to)
  (define lines '())
  (send t draw-the-lines (lambda args (set! lines (cons args lines))) from to)
  (sort lines string<? #:key (lambda (l) (format "~s" l))))
(define (random-text)
  (apply string-append
         (for/list ([i (random 6)])
           (string-append (make-string (random 5) #\space)
                          (vector-ref #("" "a" "bcd" "\t" "x  y") (random 5))
                          (if (zero? (random 6)) "" "\n")))))
(define big (make-object style-delta% 'change-size 30))

(for ([seed 8])
  (random-seed seed)
  (define t (new guides%))
  (show t)
  (for ([step 25])
    (define n (send t last-position))
    (define a (random (+ n 1)))
    (case (random 6)
      [(0 1 2) (send t insert (random-text) a)]
      [(3 4) (send t delete a (min n (+ a (random 12))))]
      [(5) (send t change-style big a (min n (+ a (random 12))))])
    (define fresh (new guides%))
    (send t copy-self-to fresh)
    (define last (send t last-paragraph))
    (define from (random (+ last 1)))
    (send f reflow-container)
    ;; draw first, as this must not depend on asking for the guides
    (define drawn (list (drawing t 0 last) (drawing t from last)))
    (with-check-info (['seed seed] ['step step] ['text (send t get-text)])
      (define c2 (new editor-canvas% [parent f] [editor fresh]))
      (check-equal? drawn (list (drawing fresh 0 last) (drawing fresh from last)))
      (check-equal? (all-guides t) (all-guides fresh))
      (send f delete-child c2))))
(exit)
