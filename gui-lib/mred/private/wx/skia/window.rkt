#lang racket/base
;; The wx window% base class for the skia platform. It follows cocoa/window.rkt
;; method for method (that file is the reference for what mred/private/*.rkt
;; calls on wx objects), with a `view%` (view.rkt) in place of an NSView.
(require racket/class
         "local.rkt"
         "view.rkt"
         "theme.rkt"
         "../common/event.rkt"
         "../common/queue.rkt"
         "../../lock.rkt"
         "../../syntax.rkt")

(provide (protect-out window%
                      queue-window-event
                      queue-window-refresh-event
                      queue-window*-event
                      flush-display
                      special-control-key
                      special-option-key
                      ->wxb
                      ->wx))

(define (->wxb wx) (make-weak-box wx))
(define (->wx wxb) (and wxb (weak-box-value wxb)))

(define special-control-key? #f)
(define special-control-key
  (case-lambda
    [() special-control-key?]
    [(on?) (set! special-control-key? (and on? #t))]))

(define special-option-key? #f)
(define special-option-key
  (case-lambda
    [() special-option-key?]
    [(on?) (set! special-option-key? (and on? #t))]))

(define window%
  (class object%
    (init-field parent
                view                  ; outer view (the analogue of `cocoa`)
                [no-show? #f])

    (define is-on? #f)
    (define accept-drag? #f)
    (define accept-parent-drag? #f)

    (super-new)

    (define eventspace (if parent
                           (send parent get-eventspace)
                           (current-eventspace)))

    (when (eventspace-shutdown? eventspace)
      (error '|GUI object initialization| "the eventspace has been shutdown"))

    (send view set-wx this)

    (unless no-show?
      (show #t))

    ;; ------------------------------------------------------------
    ;; views

    (define/public (get-view) view)
    (define/public (get-content-view) view)   ; where children and the client area live
    (define/public (get-handle) view)
    (define/public (get-client-handle) (get-content-view))
    (define/public (get-wx-window) (send parent get-wx-window))
    (define/public (get-surface) (send (get-wx-window) get-surface))

    (define/public (get-parent) parent)
    (define/public (set-parent p)
      (set! parent p))
    (define/public (get-eventspace) eventspace)

    (define/public (get-dialog-level)
      (send parent get-dialog-level))

    (define/public (make-graphics-context) #f)

    ;; ------------------------------------------------------------
    ;; focus

    (define/public (focus-is-on on?)
      (set! has-focus? on?)
      (send view set-needs-display))
    (define has-focus? #f)
    (define/public (has-keyboard-focus?) has-focus?)

    (define is-responder? #f)
    (define/public (is-responder wx on?)
      (unless (eq? on? is-responder?)
        (set! is-responder? (and on? #t))
        (send parent is-responder wx on?)))

    ;; as with Cocoa, a window can take the focus before its frame is shown,
    ;; as long as it is part of the frame (not hidden)
    (define/public (set-focus)
      (when (and (can-accept-focus?)
                 (is-enabled-to-root?)
                 (send view is-visible?))
        (send (get-wx-window) set-focus-wx this)))

    (define/public (on-set-focus) (void))
    (define/public (on-kill-focus) (void))

    (define/public (can-accept-focus?) #f)
    ;; touch hosts show their on-screen keyboard while such a window has the focus
    (define/public (wants-soft-keyboard?) #f)
    (define/public (gets-focus?) (can-accept-focus?))
    (define/public (can-be-responder?) (is-enabled-to-root?))

    ;; ------------------------------------------------------------
    ;; show / hide

    (define/public (hide-children)
      (is-responder this #f)
      (focus-is-on #f))
    (define/public (show-children)
      (void))
    (define/public (fixup-locations-children)
      (void))
    (define/public (fix-dc)
      (void))
    (define/public (paint-children)
      (void))

    (define/public (show on?)
      (atomically
       (unless (eq? (and on? #t) is-on?)
         (if on?
             (send (send parent get-content-view) add-subview view)
             (send view remove-from-superview))
         (set! is-on? (and on? #t))
         (maybe-register-as-child parent on?)
         (if on?
             (show-children)
             (begin
               (hide-children)
               (is-responder this #f)
               (send (get-wx-window) child-hidden this))))))
    (define/public (maybe-register-as-child parent on?)
      (void))
    (define/public (register-as-child parent on?)
      (send parent register-child this on?))
    (define/public (register-child child on?)
      (void))

    (define/public (on-new-child child on?)
      (if on?
          (queue-window-event
           child
           (lambda ()
             (atomically
              (send child child-accept-drag (or accept-drag? accept-parent-drag?)))))
          (send child child-accept-drag #f)))

    (define/public (is-shown?)
      (and (send view get-superview) #t))

    (define/public (is-shown-to-root?)
      (and (is-shown?)
           (send parent is-shown-to-root?)))

    (define/public (is-shown-to-before-root?)
      (and (is-shown?)
           (send parent is-shown-to-before-root?)))

    ;; ------------------------------------------------------------
    ;; enable

    (define enabled? #t)
    (define/public (is-enabled-to-root?)
      (and (is-window-enabled?/raw) (is-parent-enabled-to-root?)))
    (define/public (is-parent-enabled-to-root?)
      (send parent is-enabled-to-root?))
    (define/public (is-window-enabled?/raw)
      enabled?)
    (define/public (is-window-enabled?)
      (is-window-enabled?/raw))
    (define/public (enable on?)
      (atomically
       (set! enabled? on?)
       (when (is-parent-enabled-to-root?)
         (enable-window on?))))
    (define/public (enable-window on?)
      ;; in atomic mode
      (send view set-needs-display))

    (define skip-enter-leave? #f)
    (define/public (skip-enter-leave-events skip?)
      (set! skip-enter-leave? skip?))
    (define/public (skipping-enter-leave?) skip-enter-leave?)

    (define block-all-mouse-events? #f)
    (define/public (block-mouse-events block?)
      (set! block-all-mouse-events? block?))

    (define/public (is-group?) #f)

    ;; ------------------------------------------------------------
    ;; geometry: all positions are relative to the parent's content view,
    ;; y down, in points

    (define/public (get-x) (send view get-x))
    (define/public (get-y) (send view get-y))
    (define/public (get-width) (send view get-width))
    (define/public (get-height) (send view get-height))
    (define/public (get-position x y)
      (set-box! x (get-x))
      (set-box! y (get-y)))
    (define/public (get-size w h)
      (set-box! w (get-width))
      (set-box! h (get-height)))

    (define/public (get-client-size w h)
      (define cv (get-content-view))
      (set-box! w (send cv get-width))
      (set-box! h (send cv get-height)))

    (define/public (set-frame x y w h)
      (send view set-frame x y (max 0 w) (max 0 h)))

    (define/public (set-size x y w h)
      (let ([x (if (not x) (get-x) x)]
            [y (if (not y) (get-y) y)])
        (set-frame x y w h))
      (queue-on-size))

    (define/public (internal-move x y)
      (set-size x y (get-width) (get-height)))
    (define/public (move x y)
      (internal-move x y))

    (define/public (center a b) (void))

    ;; root (top-level surface) coordinates of the client origin
    (define/public (client-origin-in-root)
      (send (get-content-view) to-root 0 0))

    ;; root point -> client coordinates of this window
    (define event-position-wrt-wx #f)
    (define/public (set-event-positions-wrt wx)
      (set! event-position-wrt-wx wx))
    (define/public (window-point-to-view rx ry)
      (define-values (ox oy) (client-origin-in-root))
      (define x (- rx ox))
      (define y (- ry oy))
      (cond
        [event-position-wrt-wx
         (define xb (box (->long x)))
         (define yb (box (->long y)))
         (internal-client-to-screen xb yb)
         (send event-position-wrt-wx internal-screen-to-client xb yb)
         (values (unbox xb) (unbox yb))]
        [else (values x y)]))

    (define/public (screen-to-client xb yb)
      (internal-screen-to-client xb yb))
    (define/public (internal-screen-to-client xb yb)
      (define-values (fx fy) (send (get-wx-window) get-client-screen-origin))
      (define z (send (get-wx-window) get-screen-zoom))
      (define-values (ox oy) (client-origin-in-root))
      (set-box! xb (->long (- (/ (- (unbox xb) fx) z) ox)))
      (set-box! yb (->long (- (/ (- (unbox yb) fy) z) oy))))

    (define/public (client-to-screen xb yb [flip-y? #t])
      (internal-client-to-screen xb yb))
    (define/public (internal-client-to-screen xb yb [flip-y? #t])
      ;; a window zoomed out to fit the screen (mobile hosts) shows its points at `z` screen points
      (define-values (fx fy) (send (get-wx-window) get-client-screen-origin))
      (define z (send (get-wx-window) get-screen-zoom))
      (define-values (ox oy) (client-origin-in-root))
      (set-box! xb (->long (+ fx (* z (+ (unbox xb) ox)))))
      (set-box! yb (->long (+ fy (* z (+ (unbox yb) oy))))))

    ;; ------------------------------------------------------------
    ;; drag and drop of files

    (define/public (on-drop-file f) (void))
    (define/public (do-on-drop-file f)
      (if accept-drag?
          (on-drop-file (if (path? f) f (string->path f)))
          (when parent
            (send parent do-on-drop-file f))))

    (define/public (drag-accept-files on?)
      (unless (eq? (and on? #t) accept-drag?)
        (atomically
         (set! accept-drag? (and on? #t))
         (accept-drags-everywhere (or accept-drag? accept-parent-drag?)))))

    (define/public (accept-drags-everywhere on?)
      (children-accept-drag on?))
    (define/public (children-accept-drag on?)
      (void))
    (define/public (child-accept-drag on?)
      (unless (eq? (and on? #t) accept-parent-drag?)
        (set! accept-parent-drag? (and on? #t))
        (accept-drags-everywhere (or accept-drag? accept-parent-drag?))))

    ;; ------------------------------------------------------------
    ;; events

    (define/public (definitely-wants-event? e)
      #f)

    (define/public (flush)
      (send (get-wx-window) flush))

    (define/public (dispatch-on-char/sync e)
      (dispatch-on-char e #f))
    (define/public (dispatch-on-char e just-pre?)
      (cond
        [(other-modal? this) #t]
        [(call-pre-on-char this e) #t]
        [just-pre? #f]
        [else (when enabled? (on-char e)) #t]))

    (define/public (dispatch-on-event/sync e)
      (dispatch-on-event e #f))
    (define/public (dispatch-on-event e just-pre?)
      (cond
        [(other-modal? this e) #t]
        [(call-pre-on-event this e) #t]
        [just-pre? block-all-mouse-events?]
        [else (when enabled? (on-event e)) #t]))

    (define/public (call-pre-on-event w e)
      (or (send parent call-pre-on-event w e)
          (pre-on-event w e)))
    (define/public (call-pre-on-char w e)
      (or (send parent call-pre-on-char w e)
          (pre-on-char w e)))
    (define/public (pre-on-event w e) #f)
    (define/public (pre-on-char w e) #f)

    ;; Called by the surface, in the eventspace's handler thread, for input
    ;; that targets this window. Controls override `handle-mouse` and
    ;; `handle-key` to implement their own behavior after mred's pre-handlers
    ;; had their chance (the analogue of a native control's default action).
    (define/public (deliver-mouse m)
      (cond
        [(definitely-wants-event? m) (dispatch-on-event/sync m)]
        [(dispatch-on-event m #t) (void)]
        [(is-enabled-to-root?) (handle-mouse m)]
        [else (void)]))
    (define/public (deliver-key k)
      (cond
        [(definitely-wants-event? k) (dispatch-on-char/sync k)]
        [(dispatch-on-char k #t) (void)]
        [(is-enabled-to-root?) (handle-key k)]
        [else (void)]))
    (define/public (handle-mouse m) (void))
    (define/public (handle-key k) #f)

    (define/public (key-event-as-string s timestamp)
      (for ([i (in-range (string-length s))])
        (queue-window-event
         this
         (lambda ()
           (dispatch-on-char (new key-event%
                                  [key-code (string-ref s i)]
                                  [shift-down #f]
                                  [control-down #f]
                                  [meta-down #f]
                                  [alt-down #f]
                                  [x 0]
                                  [y 0]
                                  [time-stamp (->long timestamp)]
                                  [caps-down #f])
                             #f)))))

    (define/public (post-mouse-down) (void))

    (define/public (on-char s) (void))
    (define/public (on-event m) (void))
    (define/public (queue-on-size) (void))

    (define last-l? #f)
    (define last-m? #f)
    (define last-r? #f)
    (define/public (set-last-buttons l? m? r?)
      (set! last-l? l?)
      (set! last-m? m?)
      (set! last-r? r?))
    (define/public (get-last-left-button) last-l?)
    (define/public (get-last-middle-button) last-m?)
    (define/public (get-last-right-button) last-r?)

    (define wheel-steps-mode 'one)
    (define/public (get-wheel-steps-mode) wheel-steps-mode)
    (define/public (set-wheel-steps-mode mode) (set! wheel-steps-mode mode))

    (define/public (set-sticky-cursor) (void))
    (define/public (start-no-cursor-rects) (void))
    (define/public (end-no-cursor-rects) (void))

    ;; ------------------------------------------------------------
    ;; menus, refresh, cursor

    (define/public (popup-menu m x y)
      (define-values (ox oy) (client-origin-in-root))
      (send m do-popup this (+ ox x) (+ oy y)
            (lambda (thunk)
              (queue-window-event this thunk))))

    (define/public (refresh)
      (send view set-needs-display)
      (refresh-all-children))
    (define/public (refresh-all-children) (void))

    ;; ------------------------------------------------------------
    ;; accessibility (a11y.rkt, racket-gui#41): #f means "not itself a
    ;; semantic element" -- its view's subviews are still walked. Widgets
    ;; override this; plain containers (panels, the root view's owner) leave
    ;; it #f so their children are hoisted into their parent's node.
    (define/public (get-a11y-node) #f)

    (define cursor #f)
    (define/public (set-cursor c)
      (unless (eq? c cursor)
        (set! cursor c)
        (define s (get-surface))
        (when s (send s cursor-changed))))
    ;; the cursor to show over this window: its own, else the parent's
    (define/public (get-effective-cursor)
      (or cursor
          (and parent (send parent get-effective-cursor))))
    ;; the cursor a control shows by default (e.g. ibeam for text)
    (define/public (get-default-cursor) #f)

    (define/public (on-color-change)
      (send parent on-color-change))

    ;; For multi-key character composition (IME):
    (define saved-marked #f)
    (define saved-sel #f)
    (define/public (set-saved-marked v sel)
      (set! saved-marked v)
      (set! saved-sel sel))
    (define/public (get-saved-marked) saved-marked)
    (define/public (get-saved-selected) saved-sel)

    (define/public (warp-pointer x y) (void))

    (define/public (get-cursor-width-delta) 0)
    (define/public (reset-cursor-rects) (void))))

(define (->long v) (inexact->exact (floor v)))

;; ----------------------------------------

(define (queue-window-event wx thunk)
  (queue-event (send wx get-eventspace) thunk))

(define (queue-window-refresh-event wx thunk)
  (queue-refresh-event (send wx get-eventspace) thunk))

(define (queue-window*-event wxb proc)
  (let ([wx (->wx wxb)])
    (when wx
      (queue-event (send wx get-eventspace) (lambda () (proc wx))))))

(define (flush-display)
  (for ([win (in-list (get-top-level-windows))])
    (send win flush)))
