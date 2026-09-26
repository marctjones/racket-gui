#lang racket/base
;; The widget bugs found by racket-skia's tests for its old gallery toolkit (tests/BUGS.md),
;; checked against the real racket/gui widgets on the skia platform: keys on empty lists,
;; PageUp/PageDown with fractional heights, disabled controls that still take keys, focus
;; and clicks, Tab traversal into hidden containers, a button stuck pressed after a popup.
;; No handler may raise: errors in the eventspace's handler thread are collected.
(require "harness.rkt"
         racket/class
         racket/gui/base
         rackunit)

;; frames of this test live in an eventspace of their own whose errors are collected
(define errors null)
(define es
  (parameterize ([error-display-handler (lambda (msg e) (set! errors (cons msg errors)))]
                 [exit-handler void])
    (make-eventspace)))
(define-syntax-rule (in-es body ...) (parameterize ([current-eventspace es]) body ...))
(define (no-errors! what)
  (pump-events)
  (check-equal? errors '() (format "~a: no handler raised" what))
  (set! errors null))

(define keys '(down up home end prior next left right #\return #\space #\a))

;; ------------------------------------------------------------ empty lists
(in-es
 (let ()
   (define f (new frame% [label "Empty"] [width 300] [height 300]))
   (define lb (new list-box% [parent f] [label #f] [choices '()]))
   (define ch (new choice% [parent f] [label #f] [choices '()]))
   (define cf (new combo-field% [parent f] [label #f] [choices '()]))
   (define tf (new text-field% [parent f] [label #f]))
   (send f show #t)
   (define w (find-skia-window "Empty"))
   (for ([a (list lb ch cf tf)])
     (send a focus)
     (pump-events)
     (for ([k keys]) (skia-key w k))
     (click-area w a)
     (for ([k keys]) (skia-key w k))
     (no-errors! (format "empty ~a" (object-name a))))
   (check-equal? (send lb get-number) 0)
   (check-equal? (send ch get-number) 0)
   (skia-close w)))

;; ------------------------------------------------------------ PageUp / PageDown, fractional heights
(in-es
 (let ()
   (define f (new frame% [label "Pages"] [width 301] [height 333]))
   ;; a weighted layout gives the children fractional sizes
   (define outer (new vertical-panel% [parent f]))
   (define lb (new list-box% [parent outer] [label #f]
                   [choices (for/list ([i 200]) (format "row ~a" i))]))
   (define tb (new text-field% [parent outer] [label #f] [style '(multiple)]
                   [init-value (apply string-append (for/list ([i 100]) (format "line ~a\n" i)))]))
   (define tree (new list-box% [parent outer] [label #f] [style '(extended)]
                     [choices (for/list ([i 100]) (format "x ~a" i))]))
   (send f show #t)
   (define w (find-skia-window "Pages"))
   (send lb focus) (pump-events)
   (send lb set-selection 0)
   (skia-key w 'next)
   (check-true (> (send lb get-selection) 1) "PageDown moves a page in a list box")
   (define after-down (send lb get-selection))
   (skia-key w 'prior)
   (check-true (< (send lb get-selection) after-down) "PageUp moves back")
   (skia-key w 'end)
   (check-equal? (send lb get-selection) 199 "End")
   (skia-key w 'home)
   (check-equal? (send lb get-selection) 0 "Home")
   (send tb focus) (pump-events)
   (for ([i 3]) (skia-key w 'next))
   (for ([i 3]) (skia-key w 'prior))
   (send tree focus) (pump-events)
   (skia-key w 'next)
   (skia-key w 'next #:mods '(shift))
   (skia-key w 'prior)
   (no-errors! "page keys")
   (skia-close w)))

;; ------------------------------------------------------------ disabled controls
(in-es
 (let ()
   (define log null)
   (define (note! what) (set! log (cons what log)))
   (define f (new frame% [label "Disabled"] [width 420] [height 520]))
   (define tf (new text-field% [parent f] [label #f] [init-value "read only"]
                   [callback (lambda (c e) (note! 'text))]))
   (define ta (new text-field% [parent f] [label #f] [init-value "multi"] [style '(multiple)]
                   [callback (lambda (c e) (note! 'text-area))]))
   (define lb (new list-box% [parent f] [label #f] [choices '("a" "b" "c")]
                   [callback (lambda (c e) (note! 'list))]))
   (define ch (new choice% [parent f] [label #f] [choices '("one" "two" "three")]
                   [callback (lambda (c e) (note! 'choice))]))
   (define cf (new combo-field% [parent f] [label #f] [choices '("one" "two")] [init-value "combo"]
                   [callback (lambda (c e) (note! 'combo))]))
   (define sl (new slider% [parent f] [label #f] [min-value 0] [max-value 10] [init-value 3]
                   [callback (lambda (c e) (note! 'slider))]))
   (define rb (new radio-box% [parent f] [label #f] [choices '("A" "B" "C")]
                   [callback (lambda (c e) (note! 'radio))]))
   (define cb (new check-box% [parent f] [label "check"] [callback (lambda (c e) (note! 'check))]))
   (define tabs (new tab-panel% [parent f] [choices '("T1" "T2")] [min-height 60]
                     [callback (lambda (c e) (note! 'tabs))]))
   (define before (new button% [parent f] [label "before"]))
   (send f show #t)
   (define w (find-skia-window "Disabled"))
   (define all (list tf ta lb ch cf sl rb cb))
   (define (state)
     (list (send tf get-value) (send ta get-value) (send lb get-selection) (send ch get-selection)
           (send cf get-value) (send sl get-value) (send rb get-selection) (send cb get-value)
           (send tabs get-selection)))
   (define initial (state))
   (for ([a (append all (list tabs))]) (send a enable #f))
   (send before focus)
   (pump-events)
   (define (hammer a)
     (set! log null)
     (click-area w a 10 (min 10 (quotient (send a get-height) 2)))
     (for ([k keys]) (skia-key w k))
     (skia-type w "typed")
     (for ([k '(down up home end prior next)]) (skia-key w k #:mods '(shift))))
   (for ([a all])
     ;; even if the program gives it the focus, keys change nothing
     (send a focus) (pump-events)
     (hammer a)
     (check-false (eq? (send f get-focus-window) a)
                  (format "a click does not focus the disabled ~a" (object-name a)))
     (check-equal? log '() (format "disabled ~a: no callbacks (~a)" (object-name a) log)))
   (check-equal? (state) initial "disabled controls keep their state")
   ;; tab strip
   (set! log null)
   (click-area w tabs 60 8)
   (click-area w tabs (- (send tabs get-width) 30) 8)
   (check-equal? (send tabs get-selection) 0 "a disabled tab panel does not switch tabs")
   (check-equal? log '())
   ;; Tab traversal skips disabled controls
   (send before focus) (pump-events)
   (skia-key w #\tab)
   (check-false (memq (send f get-focus-window) (append all (list tabs)))
                "Tab does not land on a disabled control")
   ;; and works again once they are enabled
   (for ([a (append all (list tabs))]) (send a enable #t))
   (send lb focus) (pump-events)
   (skia-key w 'down)
   (check-equal? (send lb get-selection) 0 "an enabled list box takes keys again")
   (no-errors! "disabled")
   (skia-close w)))

;; ------------------------------------------------------------ Tab traversal and hidden containers
(in-es
 (let ()
   (define f (new frame% [label "Hidden"] [width 400] [height 300]))
   (define first (new button% [parent f] [label "first"]))
   (define hidden (new vertical-panel% [parent f]))
   (define hb (new button% [parent hidden] [label "hidden button"]))
   (define ht (new text-field% [parent hidden] [label #f]))
   (define (switch t e)
     (send t change-children
           (lambda (l) (list (if (zero? (send t get-selection)) page1 page2)))))
   (define tabs (new tab-panel% [parent f] [choices '("One" "Two")] [callback switch]))
   (define page1 (new vertical-panel% [parent tabs]))
   (define b1 (new button% [parent page1] [label "page 1"]))
   (define page2 (new vertical-panel% [parent tabs] [style '(deleted)]))
   (define b2 (new button% [parent page2] [label "page 2"]))
   (define last (new button% [parent f] [label "last"]))
   (send hidden show #f)
   (send f show #t)
   (define w (find-skia-window "Hidden"))
   (send first focus) (pump-events)
   (define visited
     (for/list ([i 6])
       (skia-key w #\tab)
       (send f get-focus-window)))
   (check-false (memq hb visited) "Tab skips the buttons of a hidden panel")
   (check-false (memq ht visited) "Tab skips the text field of a hidden panel")
   (check-false (memq b2 visited) "Tab skips the page of another tab")
   (check-not-false (memq b1 visited) "Tab reaches the current page")
   (check-not-false (memq last visited))
   ;; select the second tab
   (send tabs set-selection 1)
   (switch tabs #f)
   (pump-events)
   (define visited2
     (for/list ([i 6])
       (skia-key w #\tab)
       (send f get-focus-window)))
   (check-false (memq b1 visited2) "after switching, Tab skips the first page")
   (check-not-false (memq b2 visited2) "and reaches the second")
   (no-errors! "hidden")
   (skia-close w)))

;; ------------------------------------------------------------ popup opened during a press
(in-es
 (let ()
   (define f (new frame% [label "Popup press"] [width 300] [height 200]))
   (define b (new button% [parent f] [label "Press"] [callback void]))
   (define c (new (class canvas%
                    (super-new)
                    (inherit popup-menu)
                    (define/override (on-event e)
                      (when (send e button-down? 'left)
                        (popup-menu (let ([m (new popup-menu%)])
                                      (new menu-item% [parent m] [label "x"] [callback void])
                                      m)
                                    (send e get-x) (send e get-y)))))
                  [parent f] [min-height 80]))
   (send f show #t)
   (define w (find-skia-window "Popup press"))
   (define-values (bx by) (client->window b 0 0))
   (define bw (send b get-width))
   (define bh (send b get-height))
   (define rest (skia-snapshot w))
   ;; press the button, then a popup opens (as from a timer or another window), then release
   (define-values (px py) (client->window b (quotient bw 2) (quotient bh 2)))
   (skia-mouse w 'mouse-move px py)
   (skia-mouse w 'mouse-down px py)
   (define m (new popup-menu%))
   (new menu-item% [parent m] [label "y"] [callback void])
   (queue-callback (lambda () (send f popup-menu m 20 120)))
   (pump-events)
   (skia-key w 'escape)
   (skia-mouse w 'mouse-up px py)
   (skia-mouse w 'mouse-move 5 5)
   (pump-events)
   (check-false (region-changed? rest (skia-snapshot w) bx by bw bh)
                "the button is not left drawn pressed")
   (no-errors! "popup press")
   (skia-close w)))
