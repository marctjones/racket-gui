#lang racket/base
;; Top-level windows. A frame% is a host window (host.rkt) plus a root view
;; that holds an in-window menu bar at the top and the content view (the
;; client area that mred's top panel fills). Keyboard focus, default buttons
;; and activation are tracked here, per top-level window.
(require racket/class
         "local.rkt"
         "view.rkt"
         "surface.rkt"
         "theme.rkt"
         "window.rkt"
         "host.rkt"
         "the-host.rkt"
         "anim.rkt"
         "../../syntax.rkt"
         "../../lock.rkt"
         "../common/queue.rkt")

(provide (protect-out frame%
                      location->window
                      all-frames))

;; shown frames, for location->window
(define shown-frames (make-hasheq))
(define (all-frames) (hash-keys shown-frames))

(define frame%
  (class window%
    (init parent
          label
          x y w h
          style)
    (init [is-dialog? #f])

    (inherit get-parent
             get-eventspace
             pre-on-char pre-on-event
             on-new-child
             is-window-enabled? queue-on-size)

    (define root (new view% [w (max 1 w)] [h (max 1 h)]))
    (define content (new view% [w (max 1 w)] [h (max 1 h)]))
    (send root add-subview content)

    (super-new [parent parent]
               [view root]
               [no-show? #t])

    (send content set-wx this)

    (define is-a-dialog? is-dialog?)
    (define/public (frame-is-dialog?) is-a-dialog?)

    (define surface
      (new surface%
           [frame this]
           [root root]
           [title (or label "")]
           [x x] [y y] [w (max 1 w)] [h (max 1 h)]
           [dialog? is-dialog?]
           [style style]))
    (define host-win (send surface get-host-window))

    (define/override (get-surface) surface)
    (define/public (get-host-window) host-win)

    (define/override (get-content-view) content)
    (define/override (get-wx-window) this)

    (define/public (frame-relative-dialog-status win) #f)
    (define/override (get-dialog-level) 0)

    (define caption? (not (memq 'no-caption style)))
    (define float? (and (memq 'float style) #t))
    (define/public (can-have-sheet?) #f)
    (define/public (floating?) float?)
    (define/public (get-sheet) #f)
    (define/public (set-sheet s) (void))

    ;; ------------------------------------------------------------
    ;; geometry: the frame's size is the host window's client size; the
    ;; menu bar (when present) is drawn inside it, above the content view

    (define hide-mb? (and (memq 'hide-menu-bar style) #t))
    (define mb #f)
    (define saved-child #f)

    (define/private (menu-bar-height)
      (if (and mb (send mb has-items?)) (send mb get-bar-height) 0))

    (define/private (layout-root)
      (define-values (w h) (send host-win get-client-size))
      (send root set-frame 0 0 w h)
      (define mbh (menu-bar-height))
      (when mb (send mb set-bar-frame 0 0 w mbh))
      (send content set-frame 0 mbh w (max 0 (- h mbh))))
    (layout-root)

    (define/override (get-x)
      (define-values (x y) (send host-win get-position))
      x)
    (define/override (get-y)
      (define-values (x y) (send host-win get-position))
      y)
    (define/override (get-width)
      (define-values (w h) (send host-win get-client-size))
      w)
    (define/override (get-height)
      (define-values (w h) (send host-win get-client-size))
      h)
    (define/override (get-client-size wb hb)
      (set-box! wb (send content get-width))
      (set-box! hb (send content get-height)))

    (define/public (get-client-screen-origin)
      (send host-win get-position))
    ;; screen points per window point: < 1 when a mobile host zoomed the window out to fit
    (define/public (get-screen-zoom)
      (if (object-method-arity-includes? host-win 'get-zoom 0) (send host-win get-zoom) 1.0))

    (define/override (set-size x y w h)
      (unless (and (or (not x) (equal? x -1)) (or (not y) (equal? y -1)))
        (internal-move x y))
      (when (and w h (w . >= . 0) (h . >= . 0))
        (send host-win set-client-size (max 1 w) (max 1 h))
        (layout-root))
      (send surface invalidate))

    (define/override (internal-move x y)
      (let ([x (if (or (not x) (equal? x -1)) (get-x) x)]
            [y (if (or (not y) (equal? y -1)) (get-y) y)])
        (send host-win set-position x y)))

    (define/override (center dir wrt)
      (define-values (sw sh) (send the-host screen-size #f))
      (define-values (sx sy) (send the-host screen-origin #f))
      (define-values (rx ry rw rh)
        (if wrt
            (values (send wrt get-x) (send wrt get-y) (send wrt get-width) (send wrt get-height))
            (values sx sy sw sh)))
      (define w (get-width))
      (define h (get-height))
      (internal-move (if (memq dir '(both horizontal))
                         (max sx (+ rx (quotient (- rw w) 2)))
                         (get-x))
                     (if (memq dir '(both vertical))
                         (max sy (+ ry (quotient (- rh h) 2)))
                         (get-y))))

    (define/public (enforce-size min-x min-y max-x max-y inc-x inc-y)
      (send host-win set-min-size (max min-x 1) (max min-y 1))
      (send host-win set-max-size
            (if (negative? max-x) #f max-x)
            (if (negative? max-y) #f max-y)))

    ;; host notifications (eventspace thread)
    ;; The mred layer's layout (after on-size) gives each control its new size, and a
    ;; canvas whose size changes resets its backing store then (canvas.rkt set-size);
    ;; resetting every canvas here as well painted each one once more at its old size.
    (define/public (on-host-resize)
      (layout-root)
      (queue-on-size))
    (define/public (on-host-move)
      (queue-on-size))
    (define/public (on-host-close)
      (unless (other-modal? this)
        (when (on-close)
          (atomically
           (direct-show #f)))))

    ;; ------------------------------------------------------------
    ;; show

    (define fading-out? #f)
    (define/public (direct-show on?)
      ;; in atomic mode
      (define fade? (and is-a-dialog? (animations-on?)
                         (object-method-arity-includes? host-win 'set-alpha 1)
                         (object-method-arity-includes? host-win 'set-ignore-input 1)))
      (cond
        [(and fade? (not on?) (send host-win is-shown?))
         ;; disappear: the window stops taking input and rendering at once and fades out,
         ;; then is really hidden (unless shown again meanwhile)
         (send surface set-frozen! #t)
         (send host-win set-ignore-input #t)
         (hide-children)
         (set! fading-out? #t)
         (animate! host-win DIALOG-OUT-MS
                   (lambda (t) (send host-win set-alpha (- 1.0 t)))
                   (lambda ()
                     (set! fading-out? #f)
                     (send host-win show #f)
                     (send host-win set-alpha 1.0)
                     (send host-win set-ignore-input #f)
                     (send surface set-frozen! #f)))]
        [else
         (if on?
             (show-children)
             (hide-children))
         (when (and on? fading-out?)
           ;; shown again while fading out: stop the fade
           (set! fading-out? #f)
           (send surface set-frozen! #f)
           (send host-win set-ignore-input #f))
         (when (and fade? on? (not (send host-win is-shown?)))
           (send host-win set-alpha 0.0))
         (send host-win show on?)
         (when (and fade? on?)
           ;; appear (the dialog takes its input at once)
           (animate! host-win DIALOG-IN-MS (lambda (t) (send host-win set-alpha (max t (send host-win get-alpha))))))])
      (register-frame-shown this on?)
      (if on?
          (hash-set! shown-frames this #t)
          (hash-remove! shown-frames this))
      (when on?
        (let ([b (eventspace-wait-cursor-count (get-eventspace))])
          (set-wait-cursor-mode (not (zero? b)))))
      (send surface invalidate))

    (define/override (show on?)
      (let ([es (get-eventspace)])
        (when on?
          (when (eventspace-shutdown? es)
            (error (string->symbol
                    (format "show method in ~a" (if is-a-dialog? 'dialog% 'frame%)))
                   "the eventspace has been shutdown"))
          (when saved-child
            (if (eq? (current-thread) (eventspace-handler-thread es))
                (do-paint-children)
                (let ([s (make-semaphore)])
                  (queue-callback (lambda ()
                                    (do-paint-children)
                                    (semaphore-post s)))
                  (sync/timeout 1 s))))))
      (atomically
       (direct-show on?)))

    (define/private (do-paint-children)
      (when saved-child
        (send saved-child paint-children))
      (yield-refresh))

    (define/public (destroy)
      (atomically
       (direct-show #f)))

    (define/override (is-shown?)
      (send host-win is-shown?))
    (define/override (is-shown-to-root?)
      (is-shown?))
    (define/override (is-shown-to-before-root?) #t)
    (define/override (is-parent-enabled-to-root?) #t)

    (define/override (hide-children)
      (when saved-child
        (send saved-child hide-children)))
    (define/override (show-children)
      (when saved-child
        (send saved-child show-children)))
    (define/override (fixup-locations-children)
      (when saved-child
        (send saved-child fixup-locations-children)))
    (define/override (children-accept-drag on?)
      (when saved-child
        (send saved-child child-accept-drag on?)))
    (define/override (enable-window on?)
      (when saved-child
        (send saved-child enable-window (and on? (is-window-enabled?)))))

    (define/override (register-child child on?)
      (unless on? (error 'register-child-in-frame "did not expect #f"))
      (unless (or (not saved-child) (eq? child saved-child))
        (error 'register-child-in-frame "expected only one child"))
      (set! saved-child child)
      (on-new-child child #t))

    (define/override (refresh-all-children)
      (when saved-child
        (send saved-child refresh)))

    ;; ------------------------------------------------------------
    ;; flushing

    (define flush-disabled 0)
    (define/public (disable-flush-window)
      (set! flush-disabled (add1 flush-disabled)))
    (define/public (enable-flush-window)
      (set! flush-disabled (max 0 (sub1 flush-disabled))))

    (define/override (flush)
      (if (eq? (current-thread) (eventspace-handler-thread (get-eventspace)))
          (send surface render-now)
          (send surface request-render)))

    ;; ------------------------------------------------------------
    ;; focus and activation

    (define active? #f)
    (define focus-wx #f)

    (define/public (frame-active?) active?)
    (define/public (get-focus-wx) focus-wx)

    (define/public (set-focus-wx wx)
      (unless (eq? wx focus-wx)
        (define old focus-wx)
        (set! focus-wx wx)
        (when old
          (send old focus-is-on #f)
          (when active?
            (queue-window-event old (lambda () (send old on-kill-focus)))))
        (when wx
          (send wx focus-is-on #t)
          (when active?
            (queue-window-event wx (lambda () (send wx on-set-focus)))))
        (when active? (update-soft-keyboard)))
      (unless (send host-win is-active?)
        (when (send host-win is-shown?)
          (send host-win activate))))

    (define/public (child-hidden wx)
      ;; `wx` (and its subtree) is being hidden; drop focus inside it
      (when focus-wx
        (when (let loop ([w focus-wx])
                (cond
                  [(not w) #f]
                  [(eq? w wx) #t]
                  [(eq? w this) #f]
                  [else (loop (send w get-parent))]))
          (set-focus-wx #f))))

    (define/public (notify-responder on?)
      (when focus-wx
        (send focus-wx focus-is-on on?)
        (let ([wx focus-wx])
          (queue-window-event wx (if on?
                                     (lambda () (send wx on-set-focus))
                                     (lambda () (send wx on-kill-focus)))))))

    (define/override (is-responder wx on?)
      (when (and (not on?) (eq? wx focus-wx))
        (set-focus-wx #f)))

    (define/public (get-focus-window [even-if-not-active? #f])
      (and focus-wx
           (or even-if-not-active? active?)
           focus-wx))

    (define/private (update-soft-keyboard)
      (send the-host show-keyboard (and focus-wx (send focus-wx wants-soft-keyboard?) #t)))

    (define/public (on-host-activate on?)
      (unless (eq? on? active?)
        (set! active? on?)
        (when on? (update-soft-keyboard))
        (notify-responder on?)
        (install-wait-cursor)
        (on-activate on?)
        (send surface invalidate)))

    (define/public (on-activate on?) (void))

    ;; ------------------------------------------------------------
    ;; cursors

    (define wait-cursor? #f)
    (define/public (install-wait-cursor)
      (when wait-cursor? (send host-win set-cursor 'watch)))
    (define/public (uninstall-wait-cursor)
      (send surface cursor-changed))
    (define/public (set-wait-cursor-mode on?)
      (set! wait-cursor? on?)
      (if on?
          (install-wait-cursor)
          (uninstall-wait-cursor)))
    (define/override (set-cursor c)
      (super set-cursor c)
      (when saved-child
        (send saved-child set-cursor c)))
    (define/override (start-no-cursor-rects) (void))
    (define/override (end-no-cursor-rects) (void))

    ;; ------------------------------------------------------------
    ;; menu bar (drawn in-window, see menu-bar.rkt)

    (define/public (get-menu-bar) mb)
    (define/public (set-menu-bar _mb)
      (when mb (send root remove-subview (send mb get-bar-view)))
      (set! mb _mb)
      (when mb
        (send mb set-top-window this)
        (unless hide-mb?
          (send root add-subview (send mb get-bar-view))))
      (menu-bar-changed))
    (define/public (menu-bar-changed)
      ;; the menu bar's height may have changed: keep the client area's
      ;; size by growing or shrinking the frame
      (define old-client-h (send content get-height))
      (layout-root)
      (define new-client-h (send content get-height))
      (unless (= old-client-h new-client-h)
        (define-values (w h) (send host-win get-client-size))
        (send host-win set-client-size w (+ h (- old-client-h new-client-h)))
        (layout-root)
        (queue-on-size)))
    (define/public (install-mb) (void))

    (define/public (on-menu-click) (void))
    (define/public (on-toolbar-click) (void))
    (define/public (on-menu-command c) (void))
    (define/public (on-mdi-activate on?) (void))
    (define/public (on-close) #t)
    (define/public (designate-root-frame) (void))
    (define/public (system-menu) (void))

    ;; ------------------------------------------------------------
    ;; default buttons

    (define default-buttons (make-hasheq))
    (define checking-default? #f)
    (define/public (add-possible-default button)
      (hash-set! default-buttons button #t)
      (queue-default-button-check))
    (define/public (remove-possible-default button)
      (hash-remove! default-buttons button)
      (queue-default-button-check))
    (define/public (queue-default-button-check)
      (when (atomically
             (if checking-default?
                 #f
                 (begin
                   (set! checking-default? #t)
                   #t)))
        (queue-window-event
         this
         (lambda ()
           (set! checking-default? #f)
           (for/or ([button (in-hash-keys default-buttons)])
             (send button be-default))))))

    (define/override (call-pre-on-event w e)
      (pre-on-event w e))
    (define/override (call-pre-on-char w e)
      (pre-on-char w e))

    ;; ------------------------------------------------------------
    ;; misc

    (define/public (set-icon bm1 [bm2 #f] [mode 'both]) (void))

    (define/public (set-modified on?)
      (send host-win set-modified on?))

    (define/public (is-maximized?) (send host-win is-maximized?))
    (define/public (maximize on?) (send host-win maximize on?))
    (define/public (iconized?) (send host-win is-minimized?))
    (define/public (iconize on?) (send host-win minimize on?))
    (define/public (fullscreened?) (send host-win is-fullscreen?))
    (define/public (fullscreen on?) (send host-win fullscreen on?))

    (define/public (set-title s)
      (send host-win set-title s))

    (define color-callback void)
    (define/public (set-color-callback cb)
      (set! color-callback cb))
    (define/override (on-color-change)
      (queue-window-event this (lambda () (color-callback))))

    (define/public (display-changed) (void))
    (define/public (clean-up) (void))
    (define/public (force-window-focus) (void))

    (define/public (flip-screen y) y)))

;; ----------------------------------------

(define (location->window x y)
  (for/or ([f (in-list (all-frames))])
    (and (send f is-shown?)
         (let ([fx (send f get-x)]
               [fy (send f get-y)])
           (and (<= fx x (+ fx (send f get-width)))
                (<= fy y (+ fy (send f get-height)))
                f)))))
