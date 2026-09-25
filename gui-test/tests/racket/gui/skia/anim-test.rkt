#lang racket/base
;; Optional animations (PLT_SKIA_ANIMATIONS=1): popup menus fade in and out, dialogs appear
;; and disappear, and none of it holds back input. Also prints time to visible, time to
;; closed and time to the next input (the numbers in SKIA.md's Performance section).
(require "anim-env.rkt"
         "harness.rkt"
         racket/class
         racket/gui/base
         (only-in mred/private/wx/skia/host hevent)
         (only-in mred/private/wx/skia/anim animations-on? MENU-IN-MS MENU-OUT-MS DIALOG-IN-MS DIALOG-OUT-MS)
         rackunit)

(check-true (animations-on?))
(define (now) (current-inexact-milliseconds))
(define (ev kind x y #:button [b #f] #:buttons [bs null] #:key [k #f])
  (hevent kind x y b bs null k k #f 0 0 1 (current-milliseconds)))

;; ------------------------------------------------------------ popup menu
(define clicks 0)
(define chosen #f)
(define f (new frame% [label "Anim"] [width 400] [height 300]))
(define c (new (class canvas%
                 (define/override (on-event e) (when (send e button-down? 'left) (set! clicks (add1 clicks))))
                 (super-new))
               [parent f]))
(define m (new popup-menu%))
(for ([i 4]) (new menu-item% [parent m] [label (format "Item ~a" i)] [callback (lambda (i e) (set! chosen i))]))
(send f show #t)
(define w (find-skia-window "Anim"))
(define surface (send w get-owner))
(define root (get-field root surface))
(define (popup-view) (for/last ([v (send root get-subviews)]) v))
(define t-open (now))
(send c popup-menu m 20 20)
(pump-events 0)
(define pv (popup-view))
(check-true (< (send pv get-alpha) 1.0) "the menu starts transparent")
;; input during the fade-in is handled at once: Escape closes the menu
(skia-key w 'escape)
(define t-closed-input (now))
(check-equal? (send surface get-popups) null "Escape during the fade-in closed the menu")
;; the window gets input right away while the menu fades out
(define-values (cx cy) (client->window c 200 200))
(define t-click (now))
(send w inject (ev 'mouse-down cx cy #:button 'left #:buttons '(left)))
(send w inject (ev 'mouse-up cx cy #:button 'left))
(let loop () (when (and (zero? clicks) (< (- (now) t-click) 2000)) (yield) (loop)))
(define next-input-ms (- (now) t-click))
(check-equal? clicks 1 "a click right after closing reaches the window")
(check-true (and (memq pv (send root get-subviews)) #t) "the menu is still fading out")
(let loop () (when (and (memq pv (send root get-subviews)) (< (- (now) t-click) 2000)) (sleep 0.005) (loop)))
(define menu-closed-ms (- (now) t-closed-input))
(check-false (memq pv (send root get-subviews)) "then it leaves the window")
(check-true (skia-full-render-matches? w))
;; open again: visible after MENU-IN-MS
(define t0 (now))
(send c popup-menu m 20 20)
(pump-events 0)
(define pv2 (popup-view))
(let loop () (when (and (< (send pv2 get-alpha) 1.0) (< (- (now) t0) 2000)) (sleep 0.002) (loop)))
(define menu-visible-ms (- (now) t0))
(check-equal? (send pv2 get-alpha) 1.0)
(skia-key w 'escape)

;; ------------------------------------------------------------ dialog
(define d-es (parameterize ([current-eventspace (make-eventspace)]) (current-eventspace)))
(define d #f)
(define d-closed #f)
(define t-show (now))
(parameterize ([current-eventspace d-es])
  (queue-callback
   (lambda ()
     (set! d (new dialog% [label "Anim dialog"] [width 200] [height 100]))
     (new button% [parent d] [label "OK"] [callback (lambda (b e) (send d show #f))])
     (send d show #t)
     (set! d-closed (now)))))
(define dw (let loop () (or (find-skia-window "Anim dialog" #:wait 0.05) (loop))))
(send dw clear-alpha-log!)
(let loop () (when (and (< (send dw get-alpha) 1.0) (< (- (now) t-show) 3000)) (sleep 0.002) (loop)))
(define dialog-visible-ms (- (now) t-show))
(check-equal? (send dw get-alpha) 1.0 "the dialog fades in to opaque")
;; Escape to the dialog: show returns at once, the window fades out and ignores input
(define t-esc (now))
(send dw inject (ev 'key-down #f #f #:key 'escape))
(send dw inject (ev 'key-up #f #f #:key 'escape))
(let loop () (when (and (not d-closed) (< (- (now) t-esc) 2000)) (yield) (sleep 0.001) (loop)))
(define dialog-return-ms (and d-closed (- d-closed t-esc)))
(check-true (and d-closed #t) "show returns right away")
(check-true (send dw ignores-input?) "the fading dialog ignores input")
(check-true (send w is-active?) "the frame is active again at once")
(let loop () (when (and (send dw is-shown?) (< (- (now) t-esc) 2000)) (sleep 0.002) (loop)))
(define dialog-closed-ms (- (now) t-esc))
(check-false (send dw is-shown?) "then the dialog is hidden")
(check-true (let ([l (send dw get-alpha-log)]) (and (pair? l) (< (apply min l) 0.5))) "it faded out")

(printf "animations: menu in ~a ms, out ~a ms; dialog in ~a ms, out ~a ms\n" MENU-IN-MS MENU-OUT-MS DIALOG-IN-MS DIALOG-OUT-MS)
(printf "menu: fully visible after ~a ms; closed (gone) ~a ms after Escape; next click handled after ~a ms\n"
        (round menu-visible-ms) (round menu-closed-ms) (round next-input-ms))
(printf "dialog: fully visible after ~a ms; show returned ~a ms after Escape; gone after ~a ms\n"
        (round dialog-visible-ms) (and dialog-return-ms (round dialog-return-ms)) (round dialog-closed-ms))
(send f show #f)
