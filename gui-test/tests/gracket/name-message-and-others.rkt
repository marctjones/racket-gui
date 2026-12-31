#lang racket/base
(require racket/class
         racket/gui/base
         racket/file
         racket/list
         mrlib/name-message
         mrlib/switchable-button
         mrlib/tab-choice
         mrlib/cache-image-snip
         rackunit)

;; Check details of name-message%, switchable-button%, single-mixin
;; and the reader for cache-image-snip%

(define f (new frame% [label "test"] [width 400] [height 200]))
(send f show #t)

;; ---- name-message%: names of folders that aren't fine as labels
(define dir (make-temporary-file "names~a" 'directory))
(define (menu-for . folders)
  (define d (apply build-path dir folders))
  (make-directory* d)
  (define p (build-path d "a.txt"))
  (display-to-file "" p #:exists 'truncate)
  (define n (new name-message% [parent f]))
  (send n set-message #t p)
  (define m (new popup-menu%))
  (send n fill-popup m void)
  (send f delete-child n)
  (take (map (lambda (i) (send i get-plain-label)) (send m get-items)) (length folders)))
(check-equal? (menu-for "R&D" "plain") '("plain" "R&D"))
(define long (make-string 210 #\d))
(define long-label #f)
(check-not-exn (lambda () (set! long-label (car (menu-for long)))))
(check-equal? long-label (string-append (make-string 197 #\d) "..."))
(check-not-exn (lambda () (menu-for (make-string 150 #\&))))
(delete-directory/files dir)

;; ---- name-message%: the text is shortened as it is drawn
(define drawn #f)
(define big-font (make-object font% 40 'default))
(define rec-dc
  (new (class bitmap-dc%
         (define/override (draw-text s x y . more)
           (set! drawn s)
           (super draw-text s x y . more))
         (super-new [bitmap (make-bitmap 400 100)]))))
(define n
  (new (class name-message%
         (define/override (get-dc) rec-dc)
         (define/override (get-client-size) (values 200 60))
         (super-new))
       [parent f] [font big-font]))
(send n set-message #f "abcdefghijklmnopqrstuvwxyz")
(send n on-paint)
(check-regexp-match #rx"^abc.*[.][.][.]$" drawn)
(define-values (tw th td ta) (send rec-dc get-text-extent drawn big-font))
(check < tw 200)

;; ---- single-mixin
(define s (new (single-mixin pane%) [parent f] [alignment '(left top)]))
(check-equal? (send s place-children '((10 10 #t #f)) 100 50) '((0 0 100 10)))
(check-equal? (send s place-children '((10 10 #f #t)) 100 50) '((0 0 10 50)))

;; ---- cache-image-snip%
(define (snip-from data) (send snip-class data->snip data))
(for ([data (in-list '(x #f (1 2) (1 2 3 4 5 6)))])
  (define sn #f)
  (check-not-exn (lambda () (set! sn (snip-from data))) (format "~s" data))
  (when sn
    (check-equal? (call-with-values (lambda () (send sn get-size)) list) '(10 10))
    (check-pred object? (send sn get-bitmap))
    (check-not-exn (lambda () (send sn draw (new bitmap-dc% [bitmap (make-bitmap 20 20)])
                                    0 0 0 0 20 20 0 0 'no-caret)))))
(check-equal? (call-with-values
               (lambda () (send (snip-from (list (make-vector 16 0) 2 2 0 0)) get-size))
               list)
              '(2 2))

;; ---- switchable-button%
(define b
  (new switchable-button%
       [parent f] [label "Before"] [bitmap (make-bitmap 16 16)] [callback void]))
(send b set-label-visible #f)
(define (move type)
  (send b on-event (new mouse-event% [event-type type] [x 5] [y 5])))
(define (float-text)
  (move 'enter)
  (sleep/yield 0.8) ; it is shown after half a second
  (define w (for/first ([w (in-list (get-top-level-windows))] #:unless (eq? w f)) w))
  (define m (and w (car (send w get-children))))
  (define text (and m (get-field label m)))
  (move 'leave)
  (sleep/yield 0.8)
  text)
(check-equal? (float-text) "Before")
(send b set-label "A longer text")
(check-equal? (float-text) "A longer text")
(exit)
