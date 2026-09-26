#lang racket/base
;; A host with no OS behind it: each window is a record that keeps the last
;; presented frame, and input is injected by calling `inject` (see
;; testing.rkt). Used by the automated tests and anywhere without a display.
(require racket/class
         racket/draw
         racket/lazy-require
         "host.rkt")

(lazy-require ["metal-cocoa.rkt" (metal-context)]
              ["gpu.rkt" (make-gpu-bitmap)])

;; The headless host renders on the CPU. PLT_SKIA_GPU=1 (explicitly) on macOS gives its
;; windows offscreen GPU frames instead, as the macOS host's windows have, so that tests
;; exercise GPU rendering and readback without showing windows.
(define gpu-context
  (let ([ctx 'unknown])
    (lambda ()
      (when (eq? ctx 'unknown)
        (set! ctx (and (equal? (getenv "PLT_SKIA_GPU") "1")
                       (eq? (system-type) 'macosx)
                       (metal-context))))
      ctx)))

(provide host%
         headless-window%)

(define screen-w (let ([v (getenv "PLT_SKIA_HEADLESS_SIZE")])
                   (or (and v (let ([m (regexp-match #rx"^([0-9]+)x([0-9]+)$" v)])
                                (and m (string->number (cadr m)))))
                       1440)))
(define screen-h (let ([v (getenv "PLT_SKIA_HEADLESS_SIZE")])
                   (or (and v (let ([m (regexp-match #rx"^([0-9]+)x([0-9]+)$" v)])
                                (and m (string->number (caddr m)))))
                       900)))
(define scale (let ([v (getenv "PLT_SKIA_HEADLESS_SCALE")])
                (or (and v (string->number v)) 1.0)))

(define headless-window%
  (class* object% (host-window<%>)
    (init-field handler host
                [title ""] [x 0] [y 0] [w 100] [h 100]
                [dialog? #f])
    (define shown? #f)
    (define active? #f)
    (define frame #f)             ; last presented bitmap
    (define frame-count 0)
    (define cursor 'arrow)
    (define min-w 1) (define min-h 1)
    (define minimized? #f) (define maximized? #f) (define fullscreen? #f)
    (define modified? #f)
    (super-new)

    (define/public (get-title) title)
    (define/public (get-frame) frame)
    (define/public (get-frame-count) frame-count)
    (define/public (get-cursor) cursor)
    (define/public (is-dialog?) dialog?)
    (define/public (get-handler) handler)
    ;; the surface that owns this window (tests reach it through here)
    (define owner #f)
    (define/public (set-owner! o) (set! owner o))
    (define/public (get-owner) owner)

    (define/public (show on?)
      (unless (eq? shown? (and on? #t))
        (set! shown? (and on? #t))
        (cond
          [on?
           (send host note-window this #t)
           (activate)
           (handler (mk 'expose))]
          [else
           (send host note-window this #f)
           (when active?
             (set! active? #f)
             (handler (mk 'deactivate))
             (send host activate-next this))])))
    (define/public (is-shown?) shown?)
    (define/public (set-title s) (set! title s))
    (define/public (set-client-size nw nh)
      (define nw* (max min-w nw))
      (define nh* (max min-h nh))
      (unless (and (= nw* w) (= nh* h))
        (set! w nw*) (set! h nh*)
        (handler (mk 'resize))))
    (define/public (get-client-size) (values w h))
    (define/public (set-position nx ny)
      (unless (and (= nx x) (= ny y))
        (set! x nx) (set! y ny)
        (handler (mk 'move))))
    (define/public (get-position) (values x y))
    (define/public (get-backing-scale) scale)
    (define/public (make-frame-bitmap w h s)
      (define ctx (gpu-context))
      (and ctx (make-gpu-bitmap ctx w h #:backing-scale s)))
    (define/public (present bm [rects #f])
      (set! frame bm)
      (set! frame-count (add1 frame-count)))
    (define/public (activate)
      (unless active?
        (send host deactivate-others this)
        (set! active? #t)
        (handler (mk 'activate))))
    (define/public (deactivate)
      (when active?
        (set! active? #f)
        (handler (mk 'deactivate))))
    (define/public (is-active?) active?)
    (define/public (set-min-size mw mh) (set! min-w (max 1 mw)) (set! min-h (max 1 mh)))
    (define/public (set-max-size mw mh) (void))
    (define/public (set-cursor c) (set! cursor c))
    ;; opacity (dialog animations) and input being ignored while a window fades out
    (define alpha 1.0)
    (define alpha-log null) ; newest first, for tests
    (define/public (set-alpha a) (set! alpha a) (set! alpha-log (cons a alpha-log)))
    (define/public (get-alpha) alpha)
    (define/public (get-alpha-log) (reverse alpha-log))
    (define/public (clear-alpha-log!) (set! alpha-log null))
    (define ignore-input? #f)
    (define/public (set-ignore-input on?)
      (set! ignore-input? on?)
      (when (and on? active?)
        (deactivate)
        (send host activate-next this)))
    (define/public (ignores-input?) ignore-input?)
    (define/public (set-modified on?) (set! modified? on?))
    (define/public (minimize on?)
      (set! minimized? on?)
      (when (and (not on?) render-skipped?)
        (set! render-skipped? #f)
        (handler (mk 'expose))))
    ;; a minimized window is not rendered (surface.rkt); it is exposed when restored
    (define render-skipped? #f)
    (define/public (showing-content?) (not minimized?))
    (define/public (render-skipped!) (set! render-skipped? #t))
    (define/public (maximize on?) (set! maximized? on?))
    (define/public (is-minimized?) minimized?)
    (define/public (is-maximized?) maximized?)
    (define/public (fullscreen on?) (set! fullscreen? on?))
    (define/public (is-fullscreen?) fullscreen?)
    (define/public (destroy) (show #f))

    ;; input injection (tests); coordinates are client points
    (define/public (inject e) (unless ignore-input? (handler e)))

    (define/private (mk kind)
      (hevent kind 0 0 #f null null #f #f #f 0 0 0 (current-milliseconds)))))

(define host%
  (class* object% (host<%>)
    (define windows null)         ; shown windows, front first
    (define clip-text #f)
    (define clip-bitmap #f)
    (super-new)

    (define/public (start!) (void))
    (define/public (make-window handler
                                #:title [title ""]
                                #:x [x #f] #:y [y #f] #:w [w 100] #:h [h 100]
                                #:dialog? [dialog? #f]
                                #:parent [parent #f]
                                #:style [style null]
                                #:eventspace [get-es #f])
      (new headless-window% [handler handler] [host this]
           [title (or title "")] [x (or x 0)] [y (or y 0)] [w w] [h h]
           [dialog? dialog?]))

    (define/public (note-window win on?)
      (set! windows (remq win windows))
      (when on? (set! windows (cons win windows))))
    (define/public (deactivate-others win)
      (for ([o (in-list windows)])
        (unless (eq? o win) (send o deactivate))))
    (define/public (activate-next win)
      (for/first ([o (in-list windows)]
                  #:unless (eq? o win))
        (send o activate)))
    (define/public (get-windows) windows)

    (define/public (screen-size all?) (values screen-w (if all? screen-h (- screen-h 24))))
    (define/public (screen-origin all?) (values 0 (if all? 0 24)))
    (define/public (screen-count) 1)
    (define/public (backing-scale) scale)
    (define/public (clipboard-text) clip-text)
    (define/public (set-clipboard-text! s) (set! clip-text s))
    (define/public (clipboard-bitmap) clip-bitmap)
    (define/public (set-clipboard-bitmap! bm) (set! clip-bitmap bm))
    (define/public (bell) (void))
    (define/public (has-hover?) #t)
    (define/public (mouse-position) (values 0 0 null null))
    (define/public (dark-mode?) (equal? (getenv "PLT_SKIA_DARK") "1"))
    (define/public (reduce-motion?) #t) ; no display: no animations unless PLT_SKIA_ANIMATIONS=1
    (define/public (single-surface?) #f)
    (define keyboard? #f)
    (define/public (show-keyboard on?) (set! keyboard? (and on? #t)))
    (define/public (keyboard-shown?) keyboard?)
    (define/public (wake!) (void))))
