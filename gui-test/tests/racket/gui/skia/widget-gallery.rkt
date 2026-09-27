#lang racket/base
;; A widget gallery for the skia platform: every self-drawn control in its states
;; (normal, hover, pressed, focused, disabled, default, checked ...), on the
;; headless host. Run
;;
;;   racket widget-gallery.rkt <out-dir>          light and dark (and classic) PNGs
;;   PLT_SKIA_THEME=dark racket widget-gallery.rkt <out-dir>   one theme only
;;
;; or require it: `gallery-shots` returns the saved paths. The test suite runs it
;; (widget-gallery-test.rkt) to check that the gallery renders in every theme.
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/list
         (only-in mred/private/wx mred->wx)
         (only-in mred/private/wx/skia/local set-hover!))
(provide build-gallery gallery-shots)

;; force a visual state of a self-drawn control (its wx object)
(define (force-hover! c) (send (mred->wx c) set-hover! #t))

(define (build-gallery)
  (define f (new frame% [label "Widget Gallery"] [width 940] [height 720]))
  (define mb (new menu-bar% [parent f]))
  (define m-file (new menu% [parent mb] [label "File"]))
  (new menu-item% [parent m-file] [label "New"] [shortcut #\n] [callback void])
  (new menu-item% [parent m-file] [label "Open..."] [shortcut #\o] [callback void])
  (new separator-menu-item% [parent m-file])
  (define m-recent (new menu% [parent m-file] [label "Recent"]))
  (new menu-item% [parent m-recent] [label "notes.txt"] [callback void])
  (new menu-item% [parent m-file] [label "Save"] [shortcut #\s] [callback void])
  (define m-off (new menu-item% [parent m-file] [label "Disabled item"] [callback void]))
  (send m-off enable #f)
  (define m-edit (new menu% [parent mb] [label "Edit"]))
  (new menu-item% [parent m-edit] [label "Undo"] [shortcut #\z] [callback void])
  (new menu-item% [parent m-edit] [label "Redo"] [shortcut #\z] [shortcut-prefix '(cmd shift)] [callback void])
  (new separator-menu-item% [parent m-edit])
  (new checkable-menu-item% [parent m-edit] [label "Word wrap"] [callback void] [checked #t])
  (new checkable-menu-item% [parent m-edit] [label "Show whitespace"] [callback void])
  (new menu% [parent mb] [label "Help"])
  (define top (new horizontal-panel% [parent f] [alignment '(left top)] [spacing 12] [border 8]))
  (define (column) (new vertical-panel% [parent top] [alignment '(left top)] [spacing 8]))
  (define c1 (column))
  (define c2 (column))
  (define c3 (column))
  (define (group parent label)
    (new group-box-panel% [parent parent] [label label] [alignment '(left top)]))
  (define (row parent) (new horizontal-panel% [parent parent] [alignment '(left center)] [stretchable-height #f]))

  ;; ---- buttons
  (define g-btn (group c1 "Buttons"))
  (define r1 (row g-btn))
  (new button% [parent r1] [label "Normal"] [callback void])
  (new button% [parent r1] [label "Default"] [style '(border)] [callback void])
  (define b-dis (new button% [parent r1] [label "Disabled"] [callback void]))
  (send b-dis enable #f)
  (define r1b (row g-btn))
  (define b-hover (new button% [parent r1b] [label "Hover"] [callback void]))
  (define b-focus (new button% [parent r1b] [label "Focused"] [callback void]))
  (define b-press (new button% [parent r1b] [label "Pressed"] [callback void]))
  (define b-def-hover (new button% [parent r1b] [label "Default hover"] [style '(border)] [callback void]))

  ;; ---- check boxes
  (define g-chk (group c1 "Check boxes"))
  (define r2 (row g-chk))
  (new check-box% [parent r2] [label "Off"] [callback void])
  (define cb-on (new check-box% [parent r2] [label "On"] [callback void]))
  (send cb-on set-value #t)
  (define cb-hov (new check-box% [parent r2] [label "Hover"] [callback void]))
  (define r2b (row g-chk))
  (define cb-doff (new check-box% [parent r2b] [label "Disabled"] [callback void]))
  (send cb-doff enable #f)
  (define cb-don (new check-box% [parent r2b] [label "Disabled on"] [callback void]))
  (send cb-don set-value #t)
  (send cb-don enable #f)
  (define cb-focus (new check-box% [parent r2b] [label "Checked"] [callback void]))
  (send cb-focus set-value #t)

  ;; ---- radio boxes
  (define g-rad (group c1 "Radio boxes"))
  (define r3 (row g-rad))
  (define rb1 (new radio-box% [parent r3] [label #f] [choices '("One" "Two" "Three")] [callback void]))
  (send rb1 set-selection 1)
  (define rb2 (new radio-box% [parent r3] [label #f] [choices '("Off" "On")] [callback void]))
  (send rb2 enable #f)
  (define rb3 (new radio-box% [parent g-rad] [label #f] [choices '("Left" "Right" "Center")]
                   [style '(horizontal)] [callback void]))

  ;; ---- choice, sliders, gauges
  (define g-sel (group c1 "Choice, slider, gauge"))
  (define r4 (row g-sel))
  (new choice% [parent r4] [label #f] [choices '("Apple" "Banana" "Cherry")] [callback void])
  (define ch-dis (new choice% [parent r4] [label #f] [choices '("Disabled")] [callback void]))
  (send ch-dis enable #f)
  (define sl1 (new slider% [parent g-sel] [label #f] [min-value 0] [max-value 100] [init-value 40]
                   [callback void]))
  (define sl2 (new slider% [parent g-sel] [label #f] [min-value 0] [max-value 100] [init-value 70]
                   [callback void]))
  (send sl2 enable #f)
  (define sl3 (new slider% [parent g-sel] [label #f] [min-value 0] [max-value 100] [init-value 25]
                   [style '(horizontal plain)] [callback void]))
  (define ga0 (new gauge% [parent g-sel] [label #f] [range 100]))
  (define ga1 (new gauge% [parent g-sel] [label #f] [range 100]))
  (send ga1 set-value 45)
  (define ga2 (new gauge% [parent g-sel] [label #f] [range 100]))
  (send ga2 set-value 100)

  ;; ---- text
  (define g-txt (group c2 "Text fields"))
  (define tf1 (new text-field% [parent g-txt] [label "Name"] [init-value "Ada Lovelace"]))
  (define tf2 (new text-field% [parent g-txt] [label "Empty"] [init-value ""]))
  (define tf3 (new text-field% [parent g-txt] [label "Off"] [init-value "Disabled"]))
  (send tf3 enable #f)
  (define tf4 (new text-field% [parent g-txt] [label #f] [init-value "Multi-line\nfield with\nthree lines"]
                   [style '(multiple)] [min-height 64]))
  (define cf (new combo-field% [parent g-txt] [label "Combo"] [choices '("Red" "Green" "Blue")]))

  ;; ---- list box
  (define g-lst (group c2 "List box"))
  (define lb (new list-box% [parent g-lst] [label #f]
                  [choices '("Alpha" "Beta" "Gamma" "Delta" "Epsilon" "Zeta" "Eta")]
                  [min-height 110] [callback void]))
  (send lb select 2)
  (define lb2 (new list-box% [parent g-lst] [label #f] [choices '("Name" "One")]
                   [style '(single column-headers)] [columns '("Name" "Size")] [min-height 70]
                   [callback void]))
  (send lb2 set '("Report" "Notes" "Photo") '("12 KB" "3 KB" "2 MB"))
  (send lb2 select 0)

  ;; ---- tabs, messages
  (define g-tab (group c3 "Tab panel"))
  (define tp (new tab-panel% [parent g-tab] [choices '("General" "Advanced" "About")]
                  [callback void] [min-height 90]))
  (new message% [parent tp] [label "Tab content"])
  (define g-msg (group c3 "Messages"))
  (new message% [parent g-msg] [label "Regular message label"])
  (new message% [parent g-msg] [label "Colored message label"] [color (make-object color% 200 60 40)])
  (define m-dis (new message% [parent g-msg] [label "Disabled message label"]))
  (send m-dis enable #f)
  (new message% [parent g-msg] [label 'caution])

  ;; ---- scrolling canvas (scrollbars)
  (define g-scr (group c3 "Scrollbars"))
  (define cv (new canvas% [parent g-scr] [min-width 200] [min-height 100]
                  [style '(hscroll vscroll)]
                  [paint-callback (lambda (c dc) (send dc draw-text "Scrollable canvas" 8 8))]))
  (send cv init-manual-scrollbars 600 400 20 20 0 0)
  (send f show #t)
  (define w (find-skia-window "Widget Gallery"))
  (pump-events)
  ;; states that need a live wx object
  (for-each force-hover! (list b-hover b-def-hover cb-hov))
  (send b-focus focus)
  (pump-events)
  (values f w (list 'press b-press)))

;; Renders the gallery as it is under the current PLT_SKIA_THEME/PLT_SKIA_DARK
;; settings and saves <dir>/<name>.png (plus <name>-pressed.png with the "Pressed"
;; button held down, and <name>-popup.png with a choice's list open).
(define (gallery-shots dir name)
  (define-values (f w pressed) (build-gallery))
  (define saved '())
  (define (save! suffix)
    (define p (build-path dir (format "~a~a.png" name suffix)))
    (skia-save-png w p)
    (set! saved (cons p saved)))
  (pump-events)
  (save! "")
  ;; hold the mouse down on the "Pressed" button
  (define b (cadr pressed))
  (define-values (bx by) (client->window b (quotient (send b get-width) 2) (quotient (send b get-height) 2)))
  (skia-mouse w 'mouse-move bx by)
  (skia-mouse w 'mouse-down bx by)
  (save! "-pressed")
  (skia-mouse w 'mouse-up (+ bx 500) (+ by 500))
  (skia-mouse w 'mouse-move (+ bx 500) (+ by 500))
  ;; the Edit menu open (its title is in the menu bar at the top of the window)
  (skia-click w 60 12)
  (skia-mouse w 'mouse-move 90 78)
  (save! "-menu")
  (skia-key w 'escape)
  (pump-events)
  ;; a dialog: message, text field, check box and buttons
  (define es (make-eventspace))
  (define d
    (parameterize ([current-eventspace es])
      (define d (new dialog% [label "Rename File"] [width 360]))
      (new message% [parent d] [label "Choose a new name for the file:"])
      (new text-field% [parent d] [label #f] [init-value "report-final.txt"])
      (new check-box% [parent d] [label "Also update links"] [callback void])
      (define row (new horizontal-panel% [parent d] [alignment '(right center)] [stretchable-height #f]))
      (new button% [parent row] [label "Cancel"] [callback void])
      (new button% [parent row] [label "Rename"] [style '(border)] [callback void])
      (queue-callback (lambda () (send d show #t)))
      d))
  (define dw (find-skia-window "Rename File"))
  (pump-events)
  (when dw
    (define bm (skia-snapshot dw))
    (define p (build-path dir (format "~a-dialog.png" name)))
    (send bm save-file p 'png #:unscaled? #t)
    (set! saved (cons p saved)))
  (parameterize ([current-eventspace es]) (send d show #f))
  (pump-events)
  (send f show #f)
  (pump-events)
  (reverse saved))

(module+ main
  (require racket/file)
  (define dir (let ([v (current-command-line-arguments)])
                (if (positive? (vector-length v)) (vector-ref v 0) (current-directory))))
  (make-directory* dir)
  (define name (or (getenv "PLT_GALLERY_NAME") "gallery"))
  (with-handlers ([void (lambda (e) ((error-display-handler) (if (exn? e) (exn-message e) "error") e) (exit 1))])
    (for ([p (gallery-shots dir name)]) (printf "~a\n" p)))
  (exit 0))
