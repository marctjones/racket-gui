#lang racket/base
(require racket/class
         racket/gui/base
         framework
         rackunit)

;; Check that the autocompletion menu is in the visible
;; part of a text that is scrolled down

(define regions '())
(define t
  (new (class (text:autocomplete-mixin text:basic%)
         (define/override (get-all-words) '("alpha" "alphb" "alphc"))
         (define/override (invalidate-bitmap-cache [x 0.0] [y 0.0] [w 'end] [h 'end])
           (set! regions (cons (list x y w h) regions))
           (super invalidate-bitmap-cache x y w h))
         (super-new))))
(define f (new frame% [label "autocomplete"] [width 400] [height 300]))
(define c (new editor-canvas% [parent f] [editor t]))
(send t insert (apply string-append (for/list ([i 200]) "alp\n")))
(send f show #t)
(sleep/yield 0.3)

(define (view)
  (define bs (for/list ([i 4]) (box 0)))
  (send/apply (send t get-admin) get-view bs)
  (map unbox bs))

;; opens the menu on the given visible line; returns the top and
;; bottom of the view and of the menu, and the top of the line
(define (menu-at pick-line)
  (define from (box 0))
  (define to (box 0))
  (send t get-visible-line-range from to #f)
  (define line (pick-line (unbox from) (unbox to)))
  (send t set-position (send t line-end-position line))
  (sleep/yield 0.1)
  (set! regions '())
  (send t auto-complete)
  (define menu (car regions))
  (define v (view))
  (send t on-char (new key-event% [key-code 'escape]))
  (define ly (box 0))
  (send t position-location (send t line-start-position line) #f ly)
  (values (cadr v) (+ (cadr v) (cadddr v))
          (cadr menu) (+ (cadr menu) (cadddr menu))
          (unbox ly)))

(for ([scroll-to (in-list '(0 400))])
  (send t scroll-to-position scroll-to #f (+ scroll-to 1) 'start)
  (sleep/yield 0.2)
  ;; near the top: below the line
  (let-values ([(top bottom menu-top menu-bottom line-top) (menu-at (lambda (from to) (+ from 1)))])
    (check <= top menu-top)
    (check <= menu-bottom bottom)
    (check > menu-top line-top))
  ;; near the bottom: above the line
  (let-values ([(top bottom menu-top menu-bottom line-top) (menu-at (lambda (from to) (- to 1)))])
    (check <= top menu-top)
    (check <= menu-bottom bottom)
    (check < menu-top line-top)))

(send f show #f)
(exit)
