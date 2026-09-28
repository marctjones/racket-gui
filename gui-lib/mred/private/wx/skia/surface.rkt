#lang racket/base
;; One `surface%` per top-level window: it owns the host window, the root view,
;; the frame bitmap every view draws into, and the per-window input state
;; (hover, mouse capture, popups). Keyboard focus lives in the frame (frame.rkt).
;;
;; Threading: host callbacks may run in atomic mode in any Racket thread (the
;; macOS host calls them from inside `sendEvent:`), so `host-event` only
;; queues work into the frame's eventspace; drawing and dispatch then run in
;; that eventspace's handler thread, like every other racket/gui callback.
(require racket/class
         "local.rkt"
         racket/draw
         ffi/unsafe/atomic
         "host.rkt"
         "the-host.rkt"
         "view.rkt"
         "theme.rkt"
         "metrics.rkt"
         (only-in "gpu.rkt" call-with-gpu-bitmap-clip)
         "marked.rkt"
         "../common/event.rkt"
         "../common/queue.rkt"
         "../common/freeze.rkt"
         (only-in "../common/local.rkt" get-driver)
         (only-in racket/draw/private/local release-bitmap-storage))

(provide (protect-out surface%
                      render-view-tree))

;; The theme follows the system's appearance (light/dark, contrast) while windows are up: a
;; watcher thread polls the host about once a second and repaints every window when the
;; token set changed (not on the headless host, which never changes: PLT_SKIA_DARK is
;; read once; tests call `refresh-theme!` themselves).
(define live-surfaces (make-weak-hasheq))
(define theme-watcher #f)
(define watcher-custodian (current-custodian))

;; The same repaint action the watcher below performs, wired into theme.rkt so that a
;; live theme switch (e.g. `set-current-skia-theme!`, called from the racket-studio-tools
;; "Studio > Theme" menu) repaints every window immediately instead of waiting up to 1.5s
;; for the poll -- and so it also works on the headless host, where the watcher never runs.
(set-theme-repaint-hook!
 (lambda ()
   (for ([s (in-list (hash-keys live-surfaces))])
     (send s invalidate))))
(define (start-theme-watcher!)
  (unless (or (eq? host-kind 'headless)
              (and theme-watcher (not (thread-dead? theme-watcher))))
    (parameterize ([current-custodian watcher-custodian])
      (set! theme-watcher
            (thread (lambda ()
                      (let loop ()
                        (sleep 1.5)
                        (when (poll-theme!)
                          (for ([s (in-list (hash-keys live-surfaces))])
                            (send s invalidate)))
                        (loop))))))))

(define surface%
  (class object%
    (init-field frame            ; the wx frame%/dialog%
                root)            ; root view = the frame's client area
    (init [title ""] [x #f] [y #f] [w 100] [h 100] [dialog? #f] [style null])

    (super-new)

    (send root set-surface! this)
    (hash-set! live-surfaces this #t)
    (start-theme-watcher!)

    ;; host windows may report events while being created; ignore those
    (define ready? #f)
    (define (es) (send frame get-eventspace))

    (define host-win
      (send the-host make-window
            (lambda (e) (host-event e))
            #:title title #:x x #:y y #:w w #:h h
            #:dialog? dialog? #:style style
            #:eventspace (lambda () (es))))

    (define/public (get-host-window) host-win)
    ;; accessibility (racket-gui#41): hosts that bridge to a native
    ;; accessibility API (currently only macOS/NSAccessibility) ask for the
    ;; root view to walk the a11y tree (a11y.rkt); other hosts don't
    ;; implement this method, so nothing happens there yet (racket-gui#42)
    (when (object-method-arity-includes? host-win 'set-a11y-root! 1)
      (send host-win set-a11y-root! root))
    ;; optional host-window methods: the frame bitmap (a GPU surface; see gpu.rkt), whether
    ;; rendering is possible now (iOS in the background may not use the GPU), frame pacing
    (define host-frame? (object-method-arity-includes? host-win 'make-frame-bitmap 3))
    (define host-can-render? (object-method-arity-includes? host-win 'can-render? 0))
    (define host-paced? (object-method-arity-includes? host-win 'present-delay 0))
    (define host-showing? (object-method-arity-includes? host-win 'showing-content? 0))
    (define last-render-ms 0.0)

    (when (object-method-arity-includes? host-win 'set-owner! 1)
      (send host-win set-owner! this))

    ;; ------------------------------------------------------------
    ;; rendering

    ;; Rendering happens in a Racket thread of its own, not in the eventspace's
    ;; handler thread: programs that animate by drawing and sleeping in a
    ;; callback (e.g. the cards library) still see their frames on screen,
    ;; as they do with the native platforms, where the OS pulls the pixels.
    ;; While a canvas is in the middle of drawing into its backing store
    ;; (between the backing dc's suspend-flush and resume-flush), a render
    ;; waits for it, up to BUSY-WAIT-MSEC.
    (define bm #f)
    (define bm-dc #f)
    ;; What needs repainting: 'all, or a list of (vector l t r b) in root coordinates
    ;; (points), or null. Views report the area they cover (view.rkt), so a change
    ;; repaints only what it touched; everything else in `bm` is kept from the last frame.
    (define dirty 'all)
    (define render-count 0)
    (define render-pending? #f)
    (define render-sema (make-semaphore 0))
    (define render-lock (make-semaphore 1))
    (define busy 0)
    (define last-region 'all) ; for tests: what the last render repainted

    (define/private (post-render!)
      (defer-to-callback-end!)
      (unless render-pending?
        (set! render-pending? #t)
        (semaphore-post render-sema)))

    ;; A change made by a callback of the window's eventspace is presented when the callback
    ;; returns (a low-priority event clears `deferred?`), not in the middle of it, so a frame
    ;; never shows a view tree changed half-way (a relayout moving one control but not yet
    ;; the next) or a canvas drawn half-way outside on-paint. A callback that pauses (sleeps
    ;; or waits, e.g. to animate) lets the system go idle, which also allows a render; one that
    ;; computes for longer than BUSY-WAIT-MSEC gets a frame anyway.
    (define deferred? #f)
    (define/private (defer-to-callback-end!)
      ;; any thread, maybe atomic
      (unless deferred?
        (define e (es))
        (when (and (eq? (current-thread) (eventspace-handler-thread e))
                   (not (eventspace-shutdown? e)))
          (set! deferred? #t)
          (queue-event e (lambda () (callback-ended!)) 'lo))))
    (define/public (get-deferred?) deferred?)

    ;; The low-priority event after a callback that changed the window (the eventspace has
    ;; nothing more urgent to do). The frame is rendered and presented right here, in the
    ;; eventspace's thread, instead of waking the render thread: that saves a thread switch
    ;; and the render thread's wait for the system to go idle, i.e. a keystroke's frame is
    ;; on its way to the screen as soon as the key's callbacks are done. Not when a canvas
    ;; is in the middle of drawing (busy), and not with frame pacing (the render thread
    ;; waits for the display). PLT_SKIA_INLINE_RENDER=0 turns this off.
    (define/private (callback-ended!)
      (set! deferred? #f)
      (cond
        [(and inline-render?
              render-pending?
              (zero? busy)
              (not frozen?)
              (not (and host-paced? ((send host-win present-delay) . > . last-render-ms)))
              (semaphore-try-wait? render-sema))
         (set! render-pending? #f)
         (render/report)]
        [else (semaphore-post wake-sema)]))

    ;; posted when something the render thread may be waiting for happened: the end of a
    ;; callback, the end of a canvas's drawing
    (define wake-sema (make-semaphore 0))

    (define/public (invalidate)
      ;; any thread, maybe atomic
      (set! dirty 'all)
      (post-render!))

    (define/public (invalidate-rect l t r b)
      ;; any thread, maybe atomic
      (unless (eq? dirty 'all)
        (set! dirty (add-dirty-rect dirty (vector l t r b))))
      (post-render!))

    ;; render what is dirty, soon (any thread, maybe atomic)
    (define/public (request-render) (post-render!))

    (define/public (get-last-render-region) last-region)
    (define/public (set-full-redraw-only! on?) (set! full-only? on?))
    (define full-only? (and (getenv "PLT_SKIA_FULL_REDRAW") #t))

    (define/public (begin-busy) (set! busy (add1 busy)))
    (define/public (end-busy)
      (set! busy (max 0 (sub1 busy)))
      (when (zero? busy) (semaphore-post wake-sema)))

    (define/private (render/report)
      (with-handlers ([exn:fail? (lambda (e)
                                   ((error-display-handler)
                                    (format "error while rendering a window: ~a" (exn-message e))
                                    e))])
        (render-now)))

    (define render-thread
      (thread
       (lambda ()
         (let loop ()
           (semaphore-wait render-sema)
           ;; wake-ups from before this frame was requested are stale
           (let drain () (when (semaphore-try-wait? wake-sema) (drain)))
           (let wait ([start (current-inexact-milliseconds)])
             (define left (- BUSY-WAIT-MSEC (- (current-inexact-milliseconds) start)))
             (when (left . > . 0)
               (cond
                 ;; a canvas is drawing into its backing store: wait for it
                 [(positive? busy)
                  (sync/timeout (/ left 1000.0) wake-sema)
                  (wait start)]
                 ;; a callback is running: wait for its end, or for it to pause (the
                 ;; system goes idle)
                 [deferred?
                  (unless (eq? 'idle (sync/timeout (/ left 1000.0) wake-sema idle-evt))
                    (wait start))]
                 [else (void)])))
           ;; frame pacing: a host that shows at most one frame per display refresh (Metal)
           ;; says how long to wait; waiting here, before rendering, keeps frames fresh
           (when host-paced?
             ;; start rendering early enough to present on time
             (define d (- (send host-win present-delay) last-render-ms))
             (when (d . > . 0.0) (sleep (/ d 1000.0))))
           (set! render-pending? #f)
           (render/report)
           (loop)))))

    (define/public (get-render-count) render-count)
    (define/public (get-bitmap) bm)

    (define/public (render-now)
      (call-with-semaphore render-lock (lambda () (do-render))))

    ;; a window that fades out keeps its last frame
    (define frozen? #f)
    (define/public (set-frozen! on?) (set! frozen? on?) (unless on? (invalidate)))

    (define bm-from-host? #f)
    (define/private (make-frame-bitmap pw ph s)
      (when (and bm bm-from-host?)
        ;; GPU memory: release now rather than when the old frame is collected
        (send bm release-bitmap-storage))
      (define hb (and host-frame? (send host-win make-frame-bitmap pw ph s)))
      (set! bm-from-host? (and hb #t))
      (or hb (make-bitmap pw ph #f #:backing-scale s)))
    (define/public (frame-on-gpu?) bm-from-host?)
    (define retry-pending? #f)
    (define/private (retry-render-later!)
      (unless retry-pending?
        (set! retry-pending? #t)
        (thread (lambda ()
                  (sleep 0.1)
                  (set! retry-pending? #f)
                  (post-render!)))))

    (define/private (do-render)
      (when (and host-can-render? (pair-or-all? dirty) (not (send host-win can-render?)))
        (retry-render-later!))
      ;; a minimized window (hidden application): keep what is dirty; the host exposes the
      ;; window when it is shown again
      (define hidden? (and host-showing? (pair-or-all? dirty)
                           (not (send host-win showing-content?))
                           (begin (send host-win render-skipped!) #t)))
      (when (and (pair-or-all? dirty) (not frozen?) (not hidden?) (send host-win is-shown?)
                 (or (not host-can-render?) (send host-win can-render?)))
        (define region (begin (start-atomic) (begin0 dirty (set! dirty null) (end-atomic))))
        (define t-start (metrics-now))
        (define t-start* (current-inexact-monotonic-milliseconds))
        (define-values (w h) (send host-win get-client-size))
        (define s (send host-win get-backing-scale))
        (define pw (max 1 w))
        (define ph (max 1 h))
        (define new-bm?
          (not (and bm
                    (= (send bm get-width) pw)
                    (= (send bm get-height) ph)
                    (= (send bm get-backing-scale) s))))
        (when new-bm?
          (set! bm (make-frame-bitmap pw ph s))
          (set! bm-dc (send bm make-dc)))
        (define rects
          (if (or new-bm? full-only? (eq? region 'all))
              (list (vector 0 0 pw ph))
              (for*/list ([r (in-list region)]
                          [c (in-value (vector (max 0 (vector-ref r 0)) (max 0 (vector-ref r 1))
                                               (min pw (vector-ref r 2)) (min ph (vector-ref r 3))))]
                          #:when (and (< (vector-ref c 0) (vector-ref c 2))
                                      (< (vector-ref c 1) (vector-ref c 3))))
                c)))
        (define whole? (and (= 1 (length rects)) (equal? (car rects) (vector 0 0 pw ph))))
        (for ([r (in-list rects)])
          (define-values (l t rr b) (values (vector-ref r 0) (vector-ref r 1) (vector-ref r 2) (vector-ref r 3)))
          (define (paint)
            (send bm-dc set-origin 0 0)
            (send bm-dc set-clipping-rect l t (- rr l) (- b t))
            (send bm-dc set-background (T 'bg))
            (send bm-dc clear)
            (render-view-tree root bm-dc 0 0 (list l t rr b)))
          (if (and bm-from-host? (not whole?))
              ;; a GPU frame: keep the repaint strictly inside the rectangle (gpu.rkt)
              (call-with-gpu-bitmap-clip bm
                                          (floor (* s l)) (floor (* s t)) (ceiling (* s rr)) (ceiling (* s b))
                                          paint)
              (paint)))
        (send bm-dc set-origin 0 0)
        (send bm-dc set-clipping-region #f)
        (set! last-region (if (and (= 1 (length rects))
                                   (equal? (car rects) (vector 0 0 pw ph)))
                              'all
                              rects))
        (set! render-count (add1 render-count))
        (define t-render (metrics-now))
        (set! last-render-ms (- (current-inexact-monotonic-milliseconds) t-start*))
        (send host-win present bm (and (list? last-region) last-region))
        (when t-start
          (metrics-frame! this (send host-win get-title) t-start t-render (metrics-now) w h
                          (/ (for/sum ([r (in-list rects)])
                               (* (- (vector-ref r 2) (vector-ref r 0)) (- (vector-ref r 3) (vector-ref r 1))))
                             (* 1.0 pw ph))
                          (length rects)))))

    ;; ------------------------------------------------------------
    ;; host events

    (define/public (host-event e)
      ;; may be called in atomic mode from any thread
      (define kind (hevent-kind e))
      (case (and ready? kind)
        [(#f) (void)]
        [(expose) (invalidate)]
        [(scale) (invalidate)]
        [(live-resize) (live-resize)]
        [(mouse-move)
         ;; motion compression: while a move is waiting to be dispatched, a newer move with the
         ;; same buttons and modifiers replaces it (only the latest position matters), so a
         ;; slow handler never falls behind the pointer; any other event ends the run
         (define p pending-move)
         (cond
           [(and p
                 (equal? (hevent-buttons (unbox p)) (hevent-buttons e))
                 (equal? (hevent-mods (unbox p)) (hevent-mods e)))
            (set-box! p e)
            (set! coalesced-moves (add1 coalesced-moves))]
           [else
            (define b (box e))
            (set! pending-move b)
            (queue-host-event (lambda ()
                                (when (eq? pending-move b) (set! pending-move #f))
                                (unbox b))
                              'mouse-move)])]
        [else
         (set! pending-move #f)
         (queue-host-event (lambda () e) kind)]))

    (define pending-move #f)      ; box of the newest queued, not yet dispatched mouse-move
    (define coalesced-moves 0)
    (define/public (get-coalesced-move-count) coalesced-moves)

    ;; get-e: returns the event when it is dispatched (a coalesced move may have been updated)
    (define/private (queue-host-event get-e kind)
      (define ev (es))
      (define arrived (metrics-now))
      (unless (eventspace-shutdown? ev)
        (queue-event ev (if arrived
                            (lambda ()
                              (define id (metrics-input! kind arrived))
                              (dispatch-host-event (get-e))
                              (metrics-input-dispatched! id))
                            (lambda () (dispatch-host-event (get-e)))))))

;; During a live resize (macOS: AppKit's resize loop, in atomic mode in the eventspace's
    ;; thread at a retry point) the window's queued work, i.e. the resize just queued and
    ;; the layout and repaints it causes, is run now and the result presented, so the
    ;; content follows the resize. Gives up (and catches up later) if it would block.
    (define/private (live-resize)
      (constrained-reply (es)
                         (lambda ()
                           (let loop () (when (yield/no-sync) (loop)))
                           (set! deferred? #f)
                           (semaphore-post wake-sema)
                           (render-now))
                         (void)))

    (define/public (dispatch-host-event e)
      (when trace? (eprintf "skia: ~s\n" e))
      (case (hevent-kind e)
        [(resize) (send frame on-host-resize) (invalidate)]
        [(move) (send frame on-host-move)]
        [(close) (send frame on-host-close)]
        [(activate) (send frame on-host-activate #t)]
        [(deactivate) (send frame on-host-activate #f)
                      (cancel-capture)]
        [(mouse-down mouse-up mouse-move wheel) (dispatch-mouse e)]
        [(mouse-leave) (set-hover #f e)]
        [(key-down key-up) (dispatch-key e) (update-text-caret)]
        [(text) (clear-marked) (dispatch-text e) (update-text-caret)]
        [(marked) (show-marked e)]
        [(drop-file)
         ;; the window under the drop point, or the frame; it passes the file on to its
         ;; parent unless it accepts dropped files (drag-accept-files)
         (define wx (or (target-at (hevent-x e) (hevent-y e)) frame))
         (send wx do-on-drop-file (hevent-text e))]
        [else (void)]))

    ;; ------------------------------------------------------------
    ;; popups (menus, combo lists): while one is open it gets all input

    (define popups null) ; top first
    (define/public (push-popup p)
      (set! popups (cons p popups))
      (cancel-capture))
    (define/public (pop-popup p)
      (set! popups (remq p popups))
      (invalidate))
    (define/public (get-popups) popups)

    ;; ------------------------------------------------------------
    ;; mouse

    (define hover-wx #f)
    (define capture-wx #f)
    (define buttons-down null)

    (define/private (cancel-capture)
      (set! capture-wx #f)
      (set! buttons-down null))

    (define/private (mods-of e sym) (and (memq sym (hevent-mods e)) #t))

    (define/private (target-at x y)
      (define v (view-find-at root x y 0 0
                              (lambda (v) (and (send v get-hit?) (send v get-wx)))))
      (and v (send v get-wx)))

    (define/private (make-mouse wx type e l? m? r?)
      (define-values (lx ly) (send wx window-point-to-view (hevent-x e) (hevent-y e)))
      (new mouse-event%
           [event-type type]
           [left-down l?] [middle-down m?] [right-down r?]
           [x (->long lx)] [y (->long ly)]
           [shift-down (mods-of e 'shift)]
           [control-down (mods-of e 'control)]
           [meta-down (mods-of e 'meta)]
           [alt-down (mods-of e 'alt)]
           [caps-down (mods-of e 'caps)]
           [time-stamp (hevent-time e)]))

    (define/private (set-hover wx e)
      (unless (eq? wx hover-wx)
        (define old hover-wx)
        (set! hover-wx wx)
        (when (and old (not (send old skipping-enter-leave?)))
          (send old deliver-mouse (make-mouse old 'leave e #f #f #f)))
        (when (and wx (not (send wx skipping-enter-leave?)))
          (send wx deliver-mouse (make-mouse wx 'enter e #f #f #f)))
        (cursor-changed)))

    (define/public (get-hover-wx) hover-wx)

    (define/private (dispatch-mouse e)
      (define x (hevent-x e))
      (define y (hevent-y e))
      (cond
        [(pair? popups)
         (send (car popups) handle-mouse e)]
        [else
         (define kind (hevent-kind e))
         (define button (hevent-button e))
         (case kind
           [(mouse-down) (set! buttons-down (cons button (remq button buttons-down)))]
           [(mouse-up) (set! buttons-down (remq button buttons-down))])
         (define hit (target-at x y))
         (define target (or capture-wx hit))
         (unless capture-wx
           (set-hover hit e))
         (when (and (eq? kind 'mouse-down) (not capture-wx))
           (set! capture-wx hit))
         (when (and trace? (not (eq? kind 'mouse-move))) (eprintf "  target ~s\n" target))
         (when target
           (define l? (and (memq 'left buttons-down) #t))
           (define m? (and (memq 'middle buttons-down) #t))
           (define r? (and (memq 'right buttons-down) #t))
           (case kind
             [(wheel) (dispatch-wheel target e)]
             [else
              (define type
                (case kind
                  [(mouse-down) (case button
                                  [(right) 'right-down]
                                  [(middle) 'middle-down]
                                  [else 'left-down])]
                  [(mouse-up) (case button
                                [(right) 'right-up]
                                [(middle) 'middle-up]
                                [else 'left-up])]
                  [else 'motion]))
              ;; Mac convention: control-click is a right click
              (define ctl-right? (and (eq? (system-type) 'macosx)
                                      (mods-of e 'control)
                                      (memq type '(left-down left-up))))
              (define m (make-mouse target
                                    (if ctl-right?
                                        (if (eq? type 'left-down) 'right-down 'right-up)
                                        type)
                                    e
                                    (and l? (not ctl-right?)) m? (or r? (and ctl-right? l?))))
              (send target set-last-buttons l? m? r?)
              (send target deliver-mouse m)]))
         (when (and (eq? kind 'mouse-up) (null? buttons-down))
           (set! capture-wx #f)
           (set-hover (target-at x y) e))]))

    ;; Wheel deltas (in lines, possibly fractional from trackpads) accumulate
    ;; per target and become wheel-up/down/left/right key events, following
    ;; cocoa/window.rkt's do-wheel-event and the target's wheel-steps mode.
    (define wheel-target #f)
    (define wheel-left-x 0.0)
    (define wheel-left-y 0.0)
    (define/private (dispatch-wheel target e)
      (unless (eq? target wheel-target)
        (set! wheel-target target)
        (set! wheel-left-x 0.0)
        (set! wheel-left-y 0.0))
      (define mode (send target get-wheel-steps-mode))
      (define (emit code steps)
        (define k (make-key target code e))
        (send k set-wheel-steps (exact->inexact steps))
        (deliver-key-to target k))
      ;; returns the leftover
      (define (axis d up down)
        (cond
          [(zero? d) 0.0]
          [(eq? mode 'fraction)
           (emit (if (positive? d) up down) (abs d))
           0.0]
          [((abs d) . < . 1.0) d]
          [(eq? mode 'integer)
           (define n (truncate (abs d)))
           (emit (if (positive? d) up down) n)
           (if (positive? d) (- d n) (+ d n))]
          [else
           (emit (if (positive? d) up down) 1.0)
           (axis (if (positive? d) (- d 1.0) (+ d 1.0)) up down)]))
      (set! wheel-left-y (axis (+ wheel-left-y (hevent-dy e)) 'wheel-up 'wheel-down))
      (set! wheel-left-x (axis (+ wheel-left-x (hevent-dx e)) 'wheel-left 'wheel-right)))

    ;; ------------------------------------------------------------
    ;; keyboard

    (define/private (make-key wx code e)
      (define-values (lx ly) (if (and (hevent-x e) wx)
                                 (send wx window-point-to-view (hevent-x e) (hevent-y e))
                                 (values 0 0)))
      (new key-event%
           [key-code code]
           [shift-down (mods-of e 'shift)]
           [control-down (mods-of e 'control)]
           [meta-down (mods-of e 'meta)]
           [alt-down (mods-of e 'alt)]
           [caps-down (mods-of e 'caps)]
           [x (->long lx)] [y (->long ly)]
           [time-stamp (hevent-time e)]))

    (define/private (key-target)
      (or (send frame get-focus-wx) frame))

    (define/private (deliver-key-to wx k)
      (cond
        [(pair? popups) (send (car popups) handle-key k)]
        [else (send wx deliver-key k)]))

    (define/private (dispatch-key e)
      (define wx (key-target))
      (define k (make-key wx (hevent-key e) e))
      (define other (hevent-other-key e))
      (when (and other (not (equal? other (hevent-key e))))
        (send k set-other-shift-key-code other))
      (when (eq? (hevent-kind e) 'key-up)
        (send k set-key-release-code (send k get-key-code))
        (send k set-key-code 'release))
      (deliver-key-to wx k))

    (define/private (dispatch-text e)
      (define wx (key-target))
      (for ([c (in-string (hevent-text e))])
        (define k (make-key wx c (struct-copy hevent e [mods null])))
        (deliver-key-to wx k)))

    ;; ------------------------------------------------------------
    ;; composition (input methods, dead keys): the marked text is shown at the caret

    (define marked #f)
    (define/private (show-marked e)
      (unless marked (set! marked (new marked-text% [root root])))
      (send marked set-marked! (key-target) (or (hevent-text e) "")
            (->long (or (hevent-x e) 0)) (->long (or (hevent-y e) 0)))
      (update-text-caret))
    (define/private (clear-marked)
      (when (and marked (send marked active?))
        (send marked set-marked! #f "" 0 0)))
    (define/public (get-marked-text) (if marked (send marked get-text) ""))

    ;; tell the host where the caret is, so the OS's candidate window appears next to it
    (define caret-host? (object-method-arity-includes? host-win 'set-text-caret 4))
    (define/private (update-text-caret)
      (when caret-host?
        (unless marked (set! marked (new marked-text% [root root])))
        (define r (or (send marked get-caret-rect)
                      (send marked caret-rect-of (key-target))))
        (when r
          (send host-win set-text-caret (vector-ref r 0) (vector-ref r 1) (vector-ref r 2) (vector-ref r 3)))))

    ;; ------------------------------------------------------------
    ;; cursor

    (define/public (cursor-changed)
      (define wx (or capture-wx hover-wx))
      (define c (and wx (send wx get-effective-cursor)))
      (define img (and c (send (send c get-driver) get-image)))
      (define sym (or (and c (send (send c get-driver) get-standard))
                      (and wx (send wx get-default-cursor))
                      'arrow))
      ;; a symbol, or #(bitmap hot-x hot-y) for an image cursor
      (send host-win set-cursor (or img sym)))

    (set! ready? #t)))

(define (->long v) (inexact->exact (floor v)))

(define (pair-or-all? d) (or (eq? d 'all) (pair? d)))

;; Adds rectangle r to the list of dirty rectangles: merged into one it overlaps
;; (or touches), and the whole list becomes its bounding box beyond MAX-RECTS.
(define MAX-RECTS 6)
(define (rect-union a b)
  (vector (min (vector-ref a 0) (vector-ref b 0)) (min (vector-ref a 1) (vector-ref b 1))
          (max (vector-ref a 2) (vector-ref b 2)) (max (vector-ref a 3) (vector-ref b 3))))
(define (rects-touch? a b)
  (and (<= (vector-ref a 0) (vector-ref b 2)) (<= (vector-ref b 0) (vector-ref a 2))
       (<= (vector-ref a 1) (vector-ref b 3)) (<= (vector-ref b 1) (vector-ref a 3))))
(define (add-dirty-rect rects r)
  (define-values (touching others) (partition-rects (lambda (x) (rects-touch? x r)) rects))
  (define merged (for/fold ([m r]) ([x (in-list touching)]) (rect-union m x)))
  (define l (cons merged others))
  (if (> (length l) MAX-RECTS)
      (list (for/fold ([m (car l)]) ([x (in-list (cdr l))]) (rect-union m x)))
      l))
(define (partition-rects pred l)
  (let loop ([l l] [yes null] [no null])
    (cond [(null? l) (values yes no)]
          [(pred (car l)) (loop (cdr l) (cons (car l) yes) no)]
          [else (loop (cdr l) yes (cons (car l) no))])))
(define trace? (and (getenv "PLT_SKIA_TRACE") #t))
(define BUSY-WAIT-MSEC 100)
(define inline-render? (not (equal? (getenv "PLT_SKIA_INLINE_RENDER") "0")))
(define idle-evt (wrap-evt (system-idle-evt) (lambda (_) 'idle)))

;; A control whose drawing fails must not take the window down with it:
;; report the error (once per view) and keep rendering the others.
(define reported (make-weak-hasheq))
(define (report-draw-error v e)
  (unless (hash-ref reported v #f)
    (hash-set! reported v #t)
    ((error-display-handler) (format "error while drawing a control: ~a" (exn-message e)) e)))

;; Draw view `v` (whose superview origin is at ox, oy in root coordinates)
;; clipped to `clip` = (list l t r b) in root coordinates.
(define (render-view-tree v dc ox oy clip [alpha 1.0])
  (unless (or (send v is-hidden?) (zero? (* alpha (get-field alpha v))))
    (define a (* alpha (get-field alpha v)))
    (define vx (+ ox (send v get-x)))
    (define vy (+ oy (send v get-y)))
    (define vw (send v get-width))
    (define vh (send v get-height))
    (define c (if (get-field clips? v)
                  (list (max (car clip) vx)
                        (max (cadr clip) vy)
                        (min (caddr clip) (+ vx vw))
                        (min (cadddr clip) (+ vy vh)))
                  clip))
    (when (and (< (car c) (caddr c))
               (< (cadr c) (cadddr c)))
      (when (get-field draw-proc v)
        (send dc set-origin vx vy)
        (send dc set-clipping-rect
              (- (car c) vx) (- (cadr c) vy)
              (- (caddr c) (car c)) (- (cadddr c) (cadr c)))
        (reset-dc! dc)
        (unless (= a 1.0) (send dc set-alpha a))
        (with-handlers ([exn:fail? (lambda (e) (report-draw-error v e))])
          (send v draw dc)))
      (for ([sv (in-list (send v get-subviews))])
        (render-view-tree sv dc (- vx (get-field sx v)) (- vy (get-field sy v)) c a)))))
