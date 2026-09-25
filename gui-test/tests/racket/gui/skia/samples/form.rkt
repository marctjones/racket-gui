#lang racket
;; A data-entry form in nested panels: text-field, choice, check-box, radio-box, list-box, slider, gauge,
;; group-box-panel, tab-panel and a menu bar. Copied from racket-skia/gui/samples/form.rkt with the
;; require changed to racket/gui, and the page switching moved from the harness-only method
;; `set-callback!` into a tab-panel callback (racket/gui has no `set-callback!`).
(require racket/gui)

(define frame (new frame% [label "Order form"] [width 560]))

;; menu bar
(define mb (new menu-bar% [parent frame]))
(define file-menu (new menu% [label "&File"] [parent mb]))
(new menu-item% [label "&New"] [parent file-menu] [shortcut #\n]
     [callback (lambda (i e) (send name-field set-value ""))])
(new menu-item% [label "&Quit"] [parent file-menu] [shortcut #\q]
     [callback (lambda (i e) (send frame show #f))])
(define help-menu (new menu% [label "&Help"] [parent mb]))
(new menu-item% [label "About"] [parent help-menu]
     [callback (lambda (i e) (message-box "About" "A racket/gui form on Skia" frame '(ok)))])

(define tabs (new tab-panel% [parent frame] [choices '("Customer" "Options")]
                  [callback (lambda (tp e)
                              (printf "tab ~a\n" (send tp get-selection))
                              (send tp change-children (lambda (kids) (list (if (= (send tp get-selection) 0) customer options)))))]))

;; page 1
(define customer (new vertical-panel% [parent tabs] [alignment '(left top)]))
(define name-field (new text-field% [parent customer] [label "Name"] [init-value "Ada Lovelace"]
                        [callback (lambda (t e) (send status set-label (format "Hello, ~a" (send t get-value))))]))
(define country (new choice% [parent customer] [label "Country"] [choices '("Sweden" "Germany" "France" "Japan")]
                     [callback (lambda (c e) (printf "country ~a\n" (send c get-string-selection)))]))
(define row (new horizontal-panel% [parent customer] [stretchable-height #f]))
(define plan (new radio-box% [parent row] [label "Plan"] [choices '("Free" "Pro" "Team")] [selection 1]
                  [callback (lambda (r e) (printf "plan ~a\n" (send r get-selection)))]))
(define extras (new group-box-panel% [parent row] [label "Extras"]))
(new check-box% [parent extras] [label "Newsletter"] [value #t])
(new check-box% [parent extras] [label "Gift wrap"])
(define items (new list-box% [parent customer] [label "Products"] [choices '("Widget" "Gadget" "Gizmo" "Doohickey" "Thingamajig" "Whatsit")]
                   [selection 1] [min-height 110]
                   [callback (lambda (l e) (printf "item ~a\n" (send l get-string-selection)))]))

;; page 2 (the program hides and shows panels itself, as racket/gui programs do)
(define options (new vertical-panel% [parent tabs] [alignment '(left top)]))
(define qty (new slider% [parent options] [label "Quantity"] [min-value 1] [max-value 20] [init-value 4]
                 [callback (lambda (s e) (send gauge set-value (send s get-value)))]))
(define gauge (new gauge% [parent options] [label "Fill"] [range 20]))
(send gauge set-value 4)
(send tabs change-children (lambda (kids) (list customer)))

;; buttons
(define buttons (new horizontal-panel% [parent frame] [alignment '(right center)] [stretchable-height #f]))
(new button% [parent buttons] [label "Cancel"] [callback (lambda (b e) (send frame show #f))])
(new button% [parent buttons] [label "Order"] [style '(border)]
     [callback (lambda (b e) (send status set-label (format "Ordered for ~a" (send name-field get-value))))])
(define status (new message% [parent frame] [label "Ready"] [stretchable-width #t]))

(send frame show #t)
