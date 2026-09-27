#lang racket/base
;; canvas% and canvas-panel%, following cocoa/canvas.rkt: an outer view (border,
;; scroll bars) and a content view (the client area) that shows the backing
;; bitmap of a backing-dc% (dc.rkt). Painting goes through canvas-mixin from
;; common/, exactly as on the native platforms.
(require racket/class
         "local.rkt"
         racket/draw
         "view.rkt"
         "theme.rkt"
         "window.rkt"
         "dc.rkt"
         racket/lazy-require
         "scrollbar.rkt"
         "panel.rkt"
         "a11y.rkt"
         "../common/backing-dc.rkt"
         "../common/canvas-mixin.rkt"
         "../common/event.rkt"
         "../common/queue.rkt"
         "../../lock.rkt")

;; OpenGL is loaded only when a 'gl canvas needs it
(lazy-require ["gl.rkt" (make-offscreen-gl make-skia-gl-context read-gl-into-bitmap!
                                           log-gl-unavailable gl-software?)])

(provide (protect-out canvas%
                      canvas-panel%))

(define COMBO-W 24)
;; PLT_SKIA_CANVAS_DAMAGE=0: a canvas change repaints the whole canvas (for comparisons)
(define canvas-damage? (not (equal? (getenv "PLT_SKIA_CANVAS_DAMAGE") "0")))

(define canvas%
  (canvas-mixin
   (class (canvas-autoscroll-mixin window%)
     (init parent
           x y w h
           style
           [ignored-name #f]
           [gl-config #f])

     (inherit get-view
              get-wx-window
              get-eventspace
              is-shown-to-root?
              is-enabled-to-root?
              is-window-enabled?
              block-mouse-events
              get-x get-y
              register-as-child
              get-size get-position get-client-size
              set-focus
              has-keyboard-focus?
              is-auto-scroll? is-disabled-scroll?
              get-virtual-width get-virtual-height
              reset-auto-scroll
              refresh-for-autoscroll
              refresh-all-children
              flush)

     (define vscroll-ok? (and (or (memq 'vscroll style)
                                  (memq 'auto-vscroll style))
                              #t))
     (define vscroll? vscroll-ok?)
     (define hscroll-ok? (and (or (memq 'hscroll style)
                                  (memq 'auto-hscroll style))
                              #t))
     (define hscroll? hscroll-ok?)

     (define wants-focus? (and (not (memq 'no-focus style))
                               (not (is-panel?))))
     (define is-combo? (and (memq 'combo style) #t))
     (define has-control-border? (and (not is-combo?)
                                      (memq 'control-border style)
                                      #t))
     (define has-border? (or has-control-border? is-combo? (and (memq 'border style) #t)))

     ;; a text/combo field's inner margin (tokens.rkt `field-pad`, historically the literal
     ;; 3 here): 'compatible keeps it at 3 (unchanged); 'refined/'redesigned widen it, which
     ;; is what makes those tiers' text fields taller and roomier.
     (define-values (x-margin y-margin)
       (cond
         [has-control-border? (values (M 'field-pad) (M 'field-pad))]
         [is-combo? (values (M 'field-pad) (M 'field-pad))]
         [has-border? (values 1 1)]
         [else (values 0 0)]))

     (define canvas-style style)

     (define outer
       (new view% [x (max 0 (or x 0))] [y (max 0 (or y 0))]
            [w (max w (* 2 x-margin))] [h (max h (* 2 y-margin))]
            [draw-proc (lambda (dc w h) (draw-frame dc w h))]))
     (define content
       (new view% [draw-proc (lambda (dc w h) (draw-content dc w h))]))
     (send outer add-subview content)

     (define dc #f)

     (define/private (draw-frame dc w h)
       (cond
         [is-combo?
          (define en (is-enabled-to-root?))
          (draw-field-frame dc w h en)
          (when (has-keyboard-focus?)
            (fill-rect dc 4 (- h 2) (- w 8) 2 (T 'accent)))
          (draw-chevron dc (- w (/ COMBO-W 2) 2) (/ h 2) 9 (T (if en 'text2 'text-dis)))]
         [has-control-border?
          (define en (is-enabled-to-root?))
          (draw-field-frame dc w h en)
          (when (has-keyboard-focus?)
            (fill-rrect dc 1 (- h 2) (- w 2) 2 1 (T 'accent)))]
         [has-border?
          (stroke-rrect dc 0 0 w h 0 (T 'ctrl-border-strong))]
         [else (void)]))

     ;; a text field's frame: fill, hairline border (accent when focused), and, in the
     ;; modern look, a slightly stronger bottom edge. Redesigned tier ('field-style
     ;; 'floating-label): text-field% is shared, cross-backend mred code (no skia
     ;; text-field.rkt), so this doesn't move the label -- it gives the frame a distinct,
     ;; unmistakably different identity instead: no full border, a bottom accent bar that
     ;; thickens on focus (Material-style underline field), rather than a real floating label.
     (define/private (draw-field-frame dc w h en)
       (define r (M 'radius-ctrl))
       (define focus? (has-keyboard-focus?))
       (define underline? (eq? (M 'field-style) 'floating-label))
       (fill-rrect dc 0 0 w h r (T (if en 'field 'ctrl-dis)))
       (cond
         [underline?
          (define bar-h (if focus? 3.0 1.5))
          (fill-rect dc 0 (- h bar-h) w bar-h (T (cond [(not en) 'text-dis] [focus? 'accent] [else 'ctrl-border-strong])))]
         [else
          (stroke-rrect dc 0 0 w h r (T (if (and focus? (not (classic-theme?))) 'accent 'ctrl-border)))
          (when (and en (not focus?) (not (classic-theme?)) (positive? (M 'edge?)))
            (call-with-clip dc 0 (- h 1) w 1 (lambda () (stroke-rrect dc 0 0 w h r (T 'ctrl-edge)))))]))

     (define/private (draw-content cdc w h)
       (if is-gl?
           (draw-gl-content cdc w h)
           (draw-backing-content cdc w h)))

     (define/private (draw-backing-content cdc w h)
       (define painted?
         (and dc
              (send dc on-backing-flush
                    (lambda (bm)
                      (cond
                        [(procedure? bm)
                         (bm cdc)]
                        [else
                         (send cdc draw-bitmap bm 0 0)])))))
       (unless painted?
         (define bg (get-canvas-background-for-clearing))
         (when bg (fill-rect cdc 0 0 w h bg))
         (queue-paint)))

     (define/override (focus-is-on on?)
       (super focus-is-on on?)
       (send outer set-needs-display))

     ;; The `queue-paint' and `paint-children' methods
     ;; are defined by `canvas-mixin' from ../common/canvas-mixin
     (define/public (queue-paint) (void))
     ;; the backing dc brackets drawing with these, so that the surface does
     ;; not show a half-drawn canvas (see surface.rkt)
     (define/public (begin-backing-draw)
       (define s (send (get-wx-window) get-surface))
       (and s (begin (send s begin-busy) s)))
     (define/public (end-backing-draw s)
       (when s (send s end-busy)))
     (define/public (request-canvas-flush-delay) #f)
     (define/public (cancel-canvas-flush-delay req) (void))
     (define/public (queue-canvas-refresh-event thunk)
       (queue-window-refresh-event this thunk))
     (define/public (skip-pre-paint?) #f)

     (define/public (paint-or-queue-paint)
       (or (send dc can-backing-flush?)
           (begin (queue-paint) #f)))

     (define/public (do-canvas-backing-flush ctx)
       (when dc (send dc take-damage!))
       (send content set-needs-display))

     (define/public (schedule-periodic-backing-flush)
       (void))

     (define/public (begin-refresh-sequence)
       (send dc suspend-flush))
     (define/public (end-refresh-sequence)
       (send dc resume-flush))

     (define/private (refresh-one)
       (queue-paint))
     (define/override (refresh)
       (refresh-one)
       (refresh-all-children))

     (define/public (queue-backing-flush)
       ;; called atomically (not expecting exceptions)
       ;; repaint only what was drawn since the last flush (dc.rkt's damage): an editor
       ;; that redraws one line or its caret does not recomposite the whole canvas
       (define d (if (and dc canvas-damage?) (send dc take-damage!) 'all))
       (cond
         [(vector? d)
          (send content set-needs-display
                (vector-ref d 0) (vector-ref d 1)
                (- (vector-ref d 2) (vector-ref d 0)) (- (vector-ref d 3) (vector-ref d 1)))]
         [d (send content set-needs-display)]
         [else (void)]))

     (define/public (worthwhile-to-paint?)
       (is-shown-to-root?))

     (define/override (get-content-view) content)

     ;; ------------------------------------------------------------
     ;; OpenGL ('gl style; see gl.rkt): the context draws into an offscreen framebuffer,
     ;; `swap-buffers` reads it into `gl-bitmap`, which is what the canvas shows

     (define is-gl? (and (not is-combo?) (memq 'gl style) #t))
     (define/public (can-gl?) is-gl?)
     (define want-sync-gl? (and is-gl? gl-config (send gl-config get-sync-swap)))
     (define/public (sync-gl?) want-sync-gl?)
     (define gl-conf gl-config)
     ;; hires: GL pixels at the backing scale, as asked by the config (not with a software
     ;; provider, which renders at 1x and lets Skia upscale; see gl.rkt)
     (define gl-hires? (and is-gl? gl-config (send gl-config get-hires-mode)
                            (not (gl-software?))))
     (define gl-bitmap #f)
     (define gl-paint-queued? #f)

     ;; a gl-context<%>, or #f when OpenGL is not available (the reason is logged)
     (define/public (make-gl-context)
       (define off (and is-gl? (make-offscreen-gl gl-conf)))
       (cond
         [off (make-skia-gl-context off
                                    (lambda () (get-gl-client-size))
                                    (lambda (off) (gl-present off)))]
         [else
          (when is-gl? (log-gl-unavailable "'gl canvas"))
          #f]))

     ;; in the canvas's GL context
     (define/private (gl-present off)
       (define xb (box 0))
       (define yb (box 0))
       (get-client-size xb yb)
       (define cw (max 1 (unbox xb)))
       (define ch (max 1 (unbox yb)))
       (define scale (if gl-hires? (get-canvas-backing-scale) 1.0))
       (define bm (let ([bm gl-bitmap])
                    (if (and bm
                             (= (send bm get-width) cw)
                             (= (send bm get-height) ch)
                             (= (send bm get-backing-scale) scale))
                        bm
                        (make-bitmap cw ch #t #:backing-scale scale))))
       (read-gl-into-bitmap! off bm)
       (set! gl-bitmap bm)
       (set! gl-paint-queued? #f)
       (send content set-needs-display))

     (define/private (draw-gl-content cdc w h)
       (cond
         [gl-bitmap (send cdc draw-bitmap gl-bitmap 0 0)]
         [else
          ;; nothing swapped yet: the background, and one paint request
          (fill-rect cdc 0 0 w h (or (effective-bg) (make-object color% "black")))
          (unless gl-paint-queued?
            (set! gl-paint-queued? #t)
            (queue-paint))]))

     (super-new
      [parent parent]
      [view outer]
      [no-show? (memq 'deleted style)])

     (send content set-wx this)

     (define/public (get-canvas-backing-scale)
       (define s (send (get-wx-window) get-surface))
       (if s
           (send (send s get-host-window) get-backing-scale)
           1.0))

     ;; ------------------------------------------------------------
     ;; scroll bars

     (define/private (make-bar vertical?)
       (new scroller%
            [owner this]
            [vertical? vertical?]
            [on-change (lambda (kind) (on-bar-change (if vertical? 'vertical 'horizontal) kind))]))
     (define v-scroller (and vscroll-ok? (make-bar #t)))
     (define h-scroller (and hscroll-ok? (make-bar #f)))
     (when (and v-scroller vscroll?) (send outer add-subview (send v-scroller get-view)))
     (when (and h-scroller hscroll?) (send outer add-subview (send h-scroller get-view)))

     (define/private (on-bar-change direction kind)
       (if (is-auto-scroll?)
           (refresh-for-autoscroll)
           (on-scroll (new scroll-event%
                           [event-type kind]
                           [direction direction]
                           [position (get-scroll-pos direction)]))))

     (define/private (layout)
       (define w (send outer get-width))
       (define h (send outer get-height))
       (define sw SCROLL-WIDTH)
       (define cw (max 0 (- w (if vscroll? sw 0) (* 2 x-margin) (if is-combo? COMBO-W 0))))
       (define ch (max 0 (- h (if hscroll? sw 0) (* 2 y-margin))))
       (send content set-frame x-margin y-margin cw ch)
       (when v-scroller
         (send (send v-scroller get-view) set-frame
               (- w sw x-margin) y-margin sw (max 0 (- h (if hscroll? sw 0) (* 2 y-margin)))))
       (when h-scroller
         (send (send h-scroller get-view) set-frame
               x-margin (- h sw y-margin) (max 0 (- w (if vscroll? sw 0) (* 2 x-margin))) sw)))
     (layout)

     (set! dc (make-object dc% this (memq 'transparent canvas-style)))

     (send dc start-backing-retained)

     (queue-paint)

     (define/public (is-panel?) #f)

     (define/public (get-dc) dc)

     (define/public (make-compatible-bitmap w h)
       (make-bitmap w h #t #:backing-scale (get-canvas-backing-scale)))

     (define/override (fix-dc [refresh? #t])
       (when (dc . is-a? . dc%)
         (send dc reset-backing-retained)
         (send dc set-auto-scroll
               (if (is-auto-scroll?) (scroll-pos h-scroller) 0)
               (if (is-auto-scroll?) (scroll-pos v-scroller) 0)))
       (when refresh? (refresh-one)))

     (define/override (maybe-register-as-child parent on?)
       (register-as-child parent on?))

     (define/public (on-paint) (void))

     (define/override (set-size x y w h)
       (do-set-size x y w h))

     (define/private (do-set-size x y w h)
       (super set-size x y w h)
       (layout)
       (fix-dc)
       (when (and (is-auto-scroll?)
                  (not (is-panel?)))
         (reset-auto-scroll))
       (on-size))

     ;; this `on-size' method is for `editor-canvas%', only:
     (define/public (on-size) (void))

     (define/public (show-scrollbars h? v?)
       (let ([h? (and h? hscroll-ok?)]
             [v? (and v? vscroll-ok?)])
         (unless (and (eq? h? hscroll?)
                      (eq? v? vscroll?))
           (cond
             [(and h? (not hscroll?))
              (send outer add-subview (send h-scroller get-view))]
             [(and hscroll? (not h?))
              (send (send h-scroller get-view) remove-from-superview)])
           (set! hscroll? h?)
           (cond
             [(and v? (not vscroll?))
              (send outer add-subview (send v-scroller get-view))]
             [(and vscroll? (not v?))
              (send (send v-scroller get-view) remove-from-superview)])
           (set! vscroll? v?)
           (let ([x (box 0)] [y (box 0)] [w (box 0)] [h (box 0)])
             (get-position x y)
             (get-size w h)
             (do-set-size (unbox x) (unbox y) (unbox w) (unbox h))))))

     (define/override (do-set-scrollbars h-step v-step
                                         h-len v-len
                                         h-page v-page
                                         h-pos v-pos)
       (scroll-range h-scroller h-len)
       (scroll-page h-scroller h-page)
       (unless (= h-pos -1)
         (scroll-pos h-scroller h-pos))
       (when h-scroller
         (send h-scroller set-enabled (and h-step (positive? h-len))))
       (scroll-range v-scroller v-len)
       (scroll-page v-scroller v-page)
       (unless (= v-pos -1)
         (scroll-pos v-scroller v-pos))
       (when v-scroller
         (send v-scroller set-enabled (and v-step (positive? v-len)))))

     (define/override (reset-dc-for-autoscroll)
       (fix-dc))

     (define/private (update which scroll- v)
       (if (eq? which 'vertical)
           (scroll- v-scroller v)
           (scroll- h-scroller v)))

     (define/public (set-scroll-page which v)
       (update which scroll-page v))
     (define/public (set-scroll-range which v)
       (update which scroll-range v))
     (define/public (set-scroll-pos which v)
       (update which scroll-pos v))

     (define/private (guard-scroll skip-guard? which get-v)
       (if skip-guard?
           (get-v)
           (if (or (if (eq? which 'vertical)
                       (not vscroll-ok?)
                       (not hscroll-ok?))
                   (is-disabled-scroll?)
                   (is-auto-scroll?))
               0
               (get-v))))

     (define/public (get-scroll-page which [skip-guard? #f])
       (guard-scroll skip-guard?
                     which
                     (lambda ()
                       (scroll-page (if (eq? which 'vertical) v-scroller h-scroller)))))
     (define/public (get-scroll-range which [skip-guard? #f])
       (guard-scroll skip-guard?
                     which
                     (lambda ()
                       (scroll-range (if (eq? which 'vertical) v-scroller h-scroller)))))
     (define/public (get-scroll-pos which [skip-guard? #f])
       (guard-scroll skip-guard?
                     which
                     (lambda ()
                       (scroll-pos (if (eq? which 'vertical) v-scroller h-scroller)))))

     (define scroll-pos
       (case-lambda
         [(scroller val)
          (when scroller (send scroller set-pos val))]
         [(scroller)
          (if scroller (send scroller get-pos) 0)]))

     (define scroll-range
       (case-lambda
         [(scroller val)
          (when scroller (send scroller set-range val))]
         [(scroller)
          (if scroller (send scroller get-range) 1)]))

     (define scroll-page
       (case-lambda
         [(scroller val)
          (when scroller (send scroller set-page val))]
         [(scroller)
          (if scroller (send scroller get-page) 1)]))

     (define/override (enable-window on?)
       ;; in atomic mode
       (let ([on? (and on? (is-window-enabled?))])
         (block-mouse-events (not on?))
         (send outer set-needs-display)))

     ;; ------------------------------------------------------------
     ;; combo (used by combo-field%)

     (define combo-items null)
     (define/public (clear-combo-items)
       (set! combo-items null))
     (define/public (append-combo-item str)
       (set! combo-items (append combo-items (list str)))
       #t)
     (define/public (on-combo-select i) (void))
     ;; mred calls this after its own popup callback (see wxtextfield.rkt),
     ;; so `on-popup` is not called from here
     (define/public (popup-combo)
       (define s (send (get-wx-window) get-surface))
       (when (and s (pair? combo-items) (null? (send s get-popups)))
         (define-values (ox oy) (send outer to-root 0 0))
         ((dynamic-require 'mred/private/wx/skia/popup 'show-list-popup)
          s
          combo-items
          ox (+ oy (send outer get-height))
          (send outer get-width)
          (lambda (i)
            (when i
              (queue-window-event this (lambda () (on-combo-select i))))))))

     (define/public (on-popup) (void))
     (define/public (starting-combo) (void))
     (define/public (ending-combo) (void))
     (define current-text "")
     (define/public (set-combo-text t)
       (set! current-text t))
     (define/public (during-menu-click?) #f)

     ;; ------------------------------------------------------------
     ;; background

     (define clear-bg? (and (not (memq 'transparent canvas-style))
                            (not (memq 'no-autoclear canvas-style))))
     (define bg-col (make-object color% "white"))
     (define/public (get-canvas-background) (if (memq 'transparent canvas-style)
                                                #f
                                                (effective-bg)))
     (define/public (set-canvas-background col) (set! bg-col col))
     ;; a text field's background is the theme's field colour: mred's default for a dark
     ;; theme is black (white-on-black-panel-scheme?), which is harsher than the token
     (define/private (effective-bg)
       (if (and (or has-control-border? is-combo?)
                (not (classic-theme?))
                (or (equal? (list (send bg-col red) (send bg-col green) (send bg-col blue))
                            (if (dark-theme?) '(0 0 0) '(255 255 255)))))
           (T (if (is-enabled-to-root?) 'field 'ctrl-dis))
           bg-col))
     (define/public (get-canvas-background-for-backing) (and clear-bg? (effective-bg)))
     (define/public (get-canvas-background-for-clearing)
       (and clear-bg?
            (effective-bg)))

     (define/public (reject-partial-update r) #f)

     (define/public (on-scroll e) (void))

     ;; ------------------------------------------------------------
     ;; input

     (define/override (definitely-wants-event? e)
       (when (and wants-focus?
                  (e . is-a? . mouse-event%)
                  (send e button-down? 'left))
         (set-focus))
       (cond
         [(is-panel?) #f]
         [(and is-combo?
               (e . is-a? . mouse-event%)
               (send e button-down? 'left)
               (on-menu-click? e))
          #f]
         [else #t]))

     (define/override (handle-mouse m)
       ;; only reached for combo-button clicks and panels
       (when (and is-combo?
                  (send m button-down? 'left)
                  (on-menu-click? m))
         (popup-combo)))

     (define/private (on-menu-click? e)
       (let ([xb (box 0)]
             [yb (box 0)])
         (get-client-size xb yb)
         ((send e get-x) . > . (unbox xb))))

     (define/override (can-accept-focus?)
       wants-focus?)
     ;; the soft keyboard is for editing text: an editor canvas (editor-canvas%, text-field%,
     ;; combo-field%) showing a text editor (not a pasteboard: the cards library's game boards)
     ;; that is not locked; a plain canvas% (a game board) does not get it either
     (define/override (wants-soft-keyboard?)
       (and wants-focus?
            (object-method-arity-includes? this 'get-editor 0)
            (let ([ed (send this get-editor)])
              (and ed
                   (object-method-arity-includes? ed 'get-start-position 0) ; text%, not pasteboard%
                   (not (send ed is-locked?))))))
     (define/override (can-be-responder?)
       (and wants-focus? (is-enabled-to-root?)))

     ;; minimal: a canvas showing a text editor (text-field%, combo-field%) is
     ;; a text-field node (racket-gui#41 basic scope: role/state only, no
     ;; value/lines/caret/selection -- reading the live editor text here has
     ;; hit real lock contention with some editors' get-text, not worth
     ;; chasing for this basic pass; see SKIA.md and racket-gui#42)
     (define/override (get-a11y-node)
       (and (object-method-arity-includes? this 'get-editor 0)
            (let ([ed (send this get-editor)])
              (and ed
                   (object-method-arity-includes? ed 'get-start-position 0)
                   ;; a leaf: don't walk into the editor canvas's own
                   ;; internal scrolling sub-canvas (it wraps another
                   ;; text-editing canvas, which would otherwise recurse
                   ;; into an unbounded chain of nested text-field nodes)
                   (make-a11y-node
                    #:role 'text-field #:view (get-view)
                    #:state (append (if (is-enabled-to-root?) null '(disabled))
                                    (if (has-keyboard-focus?) '(focused) null))
                    #:children (lambda () null))))))

     (define/override (get-default-cursor)
       (and is-combo? 'arrow))

     (define/public (scroll x y)
       (when (is-auto-scroll?)
         (when (x . >= . 0) (scroll-pos h-scroller (floor (* x (scroll-range h-scroller)))))
         (when (y . >= . 0) (scroll-pos v-scroller (floor (* y (scroll-range v-scroller)))))
         (refresh-for-autoscroll)))

     (define/override (get-virtual-h-pos)
       (scroll-pos h-scroller))

     (define/override (get-virtual-v-pos)
       (scroll-pos v-scroller))

     (define/public (set-resize-corner on?)
       (void))

     (define/public (get-backing-size xb yb)
       (get-client-size xb yb))

     (define/public (get-scaled-client-size)
       (define xb (box 0))
       (define yb (box 0))
       (get-client-size xb yb)
       (define s (get-canvas-backing-scale))
       (values (inexact->exact (ceiling (* s (unbox xb))))
               (inexact->exact (ceiling (* s (unbox yb))))))

     (define/public (get-gl-client-size)
       (if (and is-gl? (not gl-hires?))
           (let ([xb (box 0)]
                 [yb (box 0)])
             (get-client-size xb yb)
             (values (unbox xb) (unbox yb)))
           (get-scaled-client-size)))

     (define/public (is-flipped?) #t)

     (define/public (resume-all-reg-blits) (void))
     (define/public (register-collecting-blit x y w h on off on-x on-y off-x off-y) (void))
     (define/public (unregister-collecting-blits) (void))
     (define/public (draw-gc-background) (void)))))

(define canvas-panel%
  (class (panel-mixin canvas%)
    (inherit get-virtual-h-pos
             get-virtual-v-pos
             get-content-view)

    (define/override (is-panel?) #t)

    ;; the children move with the scroll bars
    (define/override (reset-dc-for-autoscroll)
      (send (get-content-view) set-scroll-offset (get-virtual-h-pos) (get-virtual-v-pos))
      (super reset-dc-for-autoscroll))

    (super-new)))
