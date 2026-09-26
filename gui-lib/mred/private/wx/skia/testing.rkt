#lang racket/base
;; Scripted input and pixel probes for the skia platform, for tests.
;; Works with the headless host (PLT_SKIA_HOST=headless): events are injected
;; exactly where a real host would deliver them, and the frame a window last
;; presented is available as a bitmap. The GTK host (PLT_SKIA_HOST=gtk) has the same
;; hooks; it turns injected input into GdkEvents dispatched by GTK.
;;
;; The environment must select the platform before racket/gui is instantiated:
;;   PLT_GUI_BACKEND=skia PLT_SKIA_HOST=headless racket test.rkt
;; or use `(require mred/private/wx/skia/headless-env)` as the first require.
(require racket/class
         racket/draw
         "host.rkt"
         "the-host.rkt"
         "../common/queue.rkt")

(provide skia-host-kind
         skia-windows
         find-skia-window
         skia-window-title
         skia-window-size
         pump-events
         skia-click
         skia-drag
         skia-mouse
         skia-key
         skia-type
         skia-wheel
         skia-close
         skia-screenshot
         skia-resize
         skia-snapshot
         skia-save-png
         skia-pixel
         skia-frame-count
         skia-soft-keyboard?
         skia-last-render-region
         skia-full-render-matches?)

(define (skia-host-kind) host-kind)

(define (check-headless who)
  (unless (memq host-kind '(headless gtk))
    (error who "needs the headless or GTK host (PLT_SKIA_HOST=headless|gtk); current host: ~a" host-kind)))

;; shown windows, front-most first
(define (skia-windows)
  (check-headless 'skia-windows)
  (send the-host get-windows))

(define (skia-window-title w) (send w get-title))
(define (skia-window-size w)
  (define-values (cw ch) (send w get-client-size))
  (values cw ch))

;; find a shown window by title (string or regexp); waits for events first
(define (find-skia-window title #:wait [wait 2.0])
  (define deadline (+ (current-inexact-milliseconds) (* 1000 wait)))
  (let loop ()
    (pump-events)
    (or (for/first ([w (in-list (skia-windows))]
                    #:when (if (regexp? title)
                               (regexp-match? title (send w get-title))
                               (equal? title (send w get-title))))
          (activate-for-test w)
          w)
        (and (< (current-inexact-milliseconds) deadline)
             (begin (sleep 0.01) (loop))))))

;; The headless host activates a window when it is shown; a session without a keyboard
;; (sway headless) never gives a GTK window the focus, so give it the focus here
(define (activate-for-test w)
  (when (and (eq? host-kind 'gtk) (not (send w is-active?)))
    (send w inject (ev 'activate 0 0))
    (pump-events)))

;; Let every eventspace handle its queued events (including repaints) until
;; nothing is left to do. In the current eventspace's handler thread, events
;; are handled here by `yield`; programs running in other eventspaces (e.g.
;; one whose callbacks block in a modal dialog) are waited for until all
;; Racket threads are idle.
(define (pump-events [rounds 3])
  (define handler? (eq? (current-thread) (eventspace-handler-thread (current-eventspace))))
  (let loop ([idle 0])
    (cond
      [(and handler? (yield)) (loop 0)]
      [(< idle rounds)
       (sync/timeout 0.2 (system-idle-evt))
       (sleep 0.005)
       (loop (add1 idle))]
      [else (void)])))

(define (ev kind x y #:button [button #f] #:buttons [buttons null] #:mods [mods null]
            #:key [key #f] #:other-key [other #f] #:text [text #f]
            #:dx [dx 0] #:dy [dy 0] #:clicks [clicks 1])
  (hevent kind x y button buttons mods key other text dx dy clicks (current-milliseconds)))

(define (skia-mouse w kind x y #:button [button 'left] #:mods [mods null])
  (send w inject (ev kind x y #:button button #:mods mods))
  (pump-events))

;; press and release at x, y (window client points)
(define (skia-click w x y #:button [button 'left] #:mods [mods null])
  (send w inject (ev 'mouse-move x y #:mods mods))
  (send w inject (ev 'mouse-down x y #:button button #:mods mods))
  (send w inject (ev 'mouse-up x y #:button button #:mods mods))
  (pump-events))

;; press at x0, y0, move with the button held to x1, y1 in `steps` moves, release there
(define (skia-drag w x0 y0 x1 y1 #:button [button 'left] #:steps [steps 8])
  (send w inject (ev 'mouse-move x0 y0))
  (send w inject (ev 'mouse-down x0 y0 #:button button #:buttons (list button)))
  (pump-events 1)
  (for ([i (in-range 1 (add1 steps))])
    (define x (+ x0 (* (- x1 x0) (/ i steps))))
    (define y (+ y0 (* (- y1 y0) (/ i steps))))
    (send w inject (ev 'mouse-move x y #:buttons (list button)))
    (pump-events 1))
  (send w inject (ev 'mouse-up x1 y1 #:button button))
  (pump-events))

;; a key press (and release): key is a char or a racket key-code symbol
(define (skia-key w key #:mods [mods null] #:release? [release? #t])
  (send w inject (ev 'key-down #f #f #:key key #:mods mods))
  (when release?
    (send w inject (ev 'key-up #f #f #:key key #:mods mods)))
  (pump-events))

;; type a string, one key event per character (a newline is the Return key)
(define (skia-type w str)
  (for ([c0 (in-string str)])
    (define c (if (eqv? c0 #\newline) #\return c0))
    (send w inject (ev 'key-down #f #f #:key c))
    (send w inject (ev 'key-up #f #f #:key c)))
  (pump-events))

(define (skia-wheel w x y dy #:dx [dx 0])
  (send w inject (ev 'wheel x y #:dy dy #:dx dx))
  (pump-events))

;; the user clicks the window's close box
(define (skia-close w)
  (skia-screenshot w)
  (send w inject (ev 'close 0 0))
  (pump-events))

;; PLT_SKIA_TEST_SHOTS=<dir> with the GTK host under a Wayland compositor that grim can
;; capture (sway): saves the screen as <dir>/<n>-<window title>.png; called before a
;; window is closed, so each program driven by the tests leaves a picture of its state
(define shot-count 0)
(define (skia-screenshot w [name #f])
  (define dir (getenv "PLT_SKIA_TEST_SHOTS"))
  (when (and dir (eq? host-kind 'gtk) (find-executable-path "grim"))
    (pump-events)
    (sleep 0.1) ; the compositor shows the last frame
    (set! shot-count (add1 shot-count))
    (define file (build-path dir (format "~a-~a.png" shot-count
                                         (regexp-replace* #rx"[^A-Za-z0-9_-]+" (or name (send w get-title)) "_"))))
    (void ((dynamic-require 'racket/system 'system*) (find-executable-path "grim") (path->string file)))))

(define (skia-resize w nw nh)
  (send w set-client-size nw nh)
  (pump-events))

(define (skia-frame-count w) (send w get-frame-count))

;; the last presented frame, as a new bitmap (at the window's backing scale)
(define (skia-snapshot w)
  (pump-events)
  (define bm (send w get-frame))
  (and bm
       (let* ([s (send bm get-backing-scale)]
              [copy (make-bitmap (send bm get-width) (send bm get-height) #f
                                 #:backing-scale s)]
              [dc (send copy make-dc)])
         (send dc draw-bitmap bm 0 0)
         copy)))

(define (skia-save-png w path)
  (define bm (skia-snapshot w))
  (and bm (send bm save-file path 'png #:unscaled? #t)))

;; color at client point x, y of the last presented frame: (list r g b)
(define (skia-pixel w x y)
  (define bm (send w get-frame))
  (and bm
       (let* ([s (send bm get-backing-scale)]
              [px (bytes 0 0 0 0)])
         (send bm get-argb-pixels (inexact->exact (floor (* s x))) (inexact->exact (floor (* s y)))
               1 1 px #:unscaled? #t)
         (list (bytes-ref px 1) (bytes-ref px 2) (bytes-ref px 3)))))

;; what the window's last render repainted: 'all or a list of #(l t r b) (client points)
(define (skia-last-render-region w)
  (pump-events)
  (send (send w get-owner) get-last-render-region))

;; #t when the window's current frame (built by incremental redraws) has the same
;; pixels as a full redraw of the window now
(define (skia-full-render-matches? w)
  (pump-events)
  (define s (send w get-owner))
  (define (pixels)
    (define bm (send w get-frame))
    (define sc (send bm get-backing-scale))
    (define pw (inexact->exact (ceiling (* sc (send bm get-width)))))
    (define ph (inexact->exact (ceiling (* sc (send bm get-height)))))
    (define b (make-bytes (* 4 pw ph)))
    (send bm get-argb-pixels 0 0 pw ph b #:unscaled? #t)
    b)
  (define incremental (pixels))
  (send s invalidate)
  (send s render-now)
  (equal? incremental (pixels)))

;; is the (touch) host's soft keyboard up? (headless host: what the platform asked for)
(define (skia-soft-keyboard?)
  (pump-events)
  (send the-host keyboard-shown?))
