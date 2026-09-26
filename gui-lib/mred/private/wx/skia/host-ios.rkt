#lang racket/base
;; iOS host, over the C functions exported by the UIKit shim
;; (racket-mobile/ios-app/RacketHost.m, built with -DGUI_RUNNER):
;;   app_wait_event / app_event_fd   the input queue and its wake-up pipe
;;   app_present                     a BGRA frame -> CGImage -> the view's layer (CPU path)
;;   app_gpu_*                       the Metal drawable; app_gpu_context: the GrDirectContext,
;;                                   on which the windows' frames are GPU surfaces (gpu.rkt)
;;   app_show_keyboard, app_clipboard_*, app_stage
;;   EV_MEMORY                       memory warning / background: collect garbage, reserve 0
;;   EV_APPSTATE                     the app became inactive / active: windows deactivate / activate
;; The device has one screen (`single-surface?`): every frame fills it (the
;; UIKit view, inside the safe area and above the soft keyboard), dialogs are
;; centered over it, and the host composites the shown windows (back to front)
;; into one screen image that it presents.
(require ffi/unsafe
         ffi/unsafe/port
         (only-in ffi/unsafe/vm vm-eval)
         racket/class
         racket/draw
         racket/draw/unsafe/cairo
         (only-in racket/draw/private/local get-cairo-surface)
         "host.rkt"
         "gpu.rkt")

(provide host%)

(define-cstruct _appevent ([type _int] [key _int] [mods _int] [pad _int]
                           [x _double] [y _double] [dx _double] [dy _double]))

(define (ffi name type [fail #f])
  (get-ffi-obj name #f type (lambda () (or fail (lambda args (error name "not available in this executable"))))))

(define app-wait (ffi "app_wait_event" (_fun _double _appevent-pointer -> _int) (lambda (t e) 0)))
(define app-event-fd (ffi "app_event_fd" (_fun -> _int) (lambda () -1)))
(define app-present (ffi "app_present" (_fun _pointer _int _int _int _double -> _void)
                         (lambda args (void))))
(define app-kb (ffi "app_show_keyboard" (_fun _int -> _void) (lambda (on) (void))))
(define app-stage (ffi "app_stage" (_fun _string/utf-8 -> _void) (lambda (s) (void))))
(define app-free (ffi "app_free" (_fun _pointer -> _void) (lambda (p) (void))))
(define app-clip-get (ffi "app_clipboard_get_text" (_fun -> _pointer) (lambda () #f)))
(define app-clip-set (ffi "app_clipboard_set_text" (_fun _string/utf-8 -> _void) (lambda (s) (void))))
(define app-clip-set-png (ffi "app_clipboard_set_png" (_fun _bytes _int -> _void) (lambda (b n) (void))))
(define app-clip-get-png (ffi "app_clipboard_get_png" (_fun (n : (_ptr o _int)) -> (p : _pointer) -> (values p n))
                              (lambda () (values #f 0))))
(define app-clip-count (ffi "app_clipboard_change_count" (_fun -> _long) (lambda () 0)))
(define app-marked-text (ffi "app_marked_text" (_fun (l : (_ptr o _int)) (n : (_ptr o _int)) -> (p : _pointer) -> (values p l n))
                             (lambda () (values #f 0 0))))
(define app-set-caret (ffi "app_set_caret_rect" (_fun _double _double _double _double -> _void) (lambda args (void))))
;; GPU path (Skia on Metal): a canvas over the next drawable, or #f
(define app-gpu-available (ffi "app_gpu_available" (_fun -> _int) (lambda () 0)))
(define app-gpu-begin (ffi "app_gpu_begin_frame" (_fun _double _double _double -> _pointer) (lambda args #f)))
(define app-gpu-end (ffi "app_gpu_end_frame" (_fun -> _void) (lambda () (void))))
(define app-gpu-disable (ffi "app_gpu_disable" (_fun -> _void) (lambda () (void))))
(define app-gpu-paused (ffi "app_gpu_paused" (_fun -> _int) (lambda () 0)))
(define app-gpu-context (ffi "app_gpu_context" (_fun -> _pointer) (lambda () #f)))
;; PLT_SKIA_IOS_TRACE=1: log each composite (to the app's startup log)
(define ios-trace? (and (getenv "PLT_SKIA_IOS_TRACE") #t))
(define app-max-fps (ffi "app_max_fps" (_fun -> _int) (lambda () 60)))

;; window sizes and positions are exact integers (points)
(define (ifloor v) (inexact->exact (floor v)))
;; the smallest zoom for windows larger than the screen (below it, they are clipped)
(define min-zoom 0.4)

(define EV_DOWN 1) (define EV_MOVE 2) (define EV_UP 3) (define EV_CHAR 4)
(define EV_KEY 5) (define EV_WHEEL 6) (define EV_RESIZE 7) (define EV_HOVER 8)
(define EV_MARKED 11) (define EV_HOME 12) (define EV_MEMORY 13) (define EV_APPSTATE 14)
(define (mods-of m)
  (append (if (positive? (bitwise-and m 1)) '(shift) null)
          (if (positive? (bitwise-and m 2)) '(meta) null)
          (if (positive? (bitwise-and m 4)) '(control) null)
          (if (positive? (bitwise-and m 8)) '(alt) null)
          (if (positive? (bitwise-and m 16)) '(caps) null)))
(define (key-code k)
  (case k
    [(1) #\backspace] [(2) #\return] [(3) #\tab] [(4) 'left] [(5) 'right]
    [(6) 'up] [(7) 'down] [(8) 'escape] [(9) #\rubout] [(10) 'home] [(11) 'end]
    [(12) 'prior] [(13) 'next]
    [else (if (<= 14 k 25)
              (string->symbol (format "f~a" (- k 13)))
              #f)]))

;; how the frame reaches the screen: 'gpu (Metal drawable) or 'cpu (CGImage)
(define present-mode
  (let ([v (getenv "PLT_SKIA_IOS_PRESENT")])
    (cond [(equal? v "cpu") 'cpu]
          [(equal? v "gpu") 'gpu]
          [else 'auto])))

(define ios-window%
  (class* object% (host-window<%>)
    (init-field handler host [title ""] [dialog? #f] [w 100] [h 100] [get-es #f])
    (super-new)
    (define shown? #f)
    (define active? #f)
    (define frame #f)
    (define x 0) (define y 0)

    (define/public (get-handler) handler)
    (define/public (get-eventspace) (and get-es (get-es)))
    (define/public (is-dialog?) dialog?)
    (define/public (get-frame) frame)
    (define/public (get-title) title)
    ;; Windows whose minimum size (the content's: fixed-size game boards, wide dialogs) is
    ;; larger than the screen are zoomed out to fit instead of being clipped: the window gets
    ;; a logical size that holds its content and a smaller backing scale (host scale * zoom),
    ;; so its frame is rendered, crisply, at the pixel size it occupies on the screen; input
    ;; is mapped back by the host (screen points / zoom).
    (define req-w w) (define req-h h)  ; the size the program asked for
    (define min-w 1) (define min-h 1)
    (define zoom 1.0)
    (define zoom-sw #f)  ; the screen width the zoom was chosen for
    (define/public (get-zoom) zoom)
    ;; the size on the screen, in screen points
    (define/public (get-screen-size) (values (* zoom w) (* zoom h)))
    (define/public (fit-screen!)
      ;; frames fill the screen; dialogs keep their size (at most the screen), centered
      (define-values (sw sh) (send host screen-size #t))
      ;; only the width decides: a window taller than the screen (above the soft keyboard, say)
      ;; stays clipped as before, and zooming out for the keyboard would be worse
      (define z0 (let ([z (min 1.0 (/ sw (max 1 min-w)))])
                   (if (< z 1.0) (max min-zoom z) 1.0)))
      ;; Some programs size their content from the backing scale (bitmaps in device pixels):
      ;; their minimum grows as the zoom shrinks. So a window is zoomed out once per screen
      ;; width; later minimums may zoom it back in, not further out.
      (define z (if (and (< zoom 1.0) (eqv? sw zoom-sw)) (max z0 zoom) z0))
      (set! zoom-sw sw)
      (define-values (nw nh)
        (cond
          [dialog?
           (define dw (max req-w min-w)) (define dh (max req-h min-h))
           (values (min dw (ifloor (/ sw z))) (min dh (ifloor (/ sh z))))]
          ;; a program that DrRacket runs shows in at most `user-window-fraction` of the screen: the rest is DrRacket
          ;; (App Review 3.3.1(B): the executed program's window is <= 80% of the viewing area, the environment stays visible)
          [else (values (ifloor (/ sw z)) (ifloor (/ (* sh (send host user-window-fraction this)) z)))]))
      ;; with whole points, the zoom that makes the window fit exactly
      (define nz (if (= z 1.0) 1.0 (exact->inexact (min 1 (/ sw (max nw 1)) (/ sh (max nh 1))))))
      (define nx (if dialog? (max 0 (ifloor (/ (- sw (* nz nw)) 2))) 0))
      (define ny (if dialog? (max 0 (ifloor (/ (- sh (* nz nh)) 3))) 0))
      (set! x nx) (set! y ny)
      (define zoomed? (not (= nz zoom)))
      (set! zoom nz)
      (unless (and (= nw w) (= nh h) (not zoomed?))
        (set! w nw) (set! h nh)
        (notify 'resize))
      (when zoomed?
        (send host stage! (format "window ~s zoomed to ~a: minimum ~ax~a, size ~ax~a, screen ~ax~a"
                                  title (/ (round (* 100 nz)) 100.0) min-w min-h nw nh sw sh))
        (notify 'scale)))

    (define/public (notify kind)
      (handler (hevent kind 0 0 #f null null #f #f #f 0 0 0 (current-milliseconds))))

    (define/public (show on?)
      (unless (eq? shown? (and on? #t))
        (set! shown? (and on? #t))
        (when on? (fit-screen!))
        ;; a hidden window's frame is not presented again (its program, and the memory
        ;; behind the bitmap, may be gone: an app's custodian shut down)
        (unless on? (set! frame #f) (set! zoom-sw #f))
        (send host note-window this on?)
        (when on? (notify 'expose))))
    (define/public (is-shown?) shown?)
    (define/public (set-title s) (set! title s))
    (define/public (set-client-size nw nh)
      (set! req-w nw) (set! req-h nh)
      (set! w nw) (set! h nh)
      (fit-screen!))
    (define/public (get-client-size) (values w h))
    (define/public (set-position nx ny) (void))
    (define/public (get-position) (values x y))
    (define/public (get-backing-scale) (* zoom (send host backing-scale)))
    ;; the frame: a GPU surface on the host's context when frames are on the GPU
    (define/public (make-frame-bitmap fw fh s) (send host make-frame-bitmap fw fh s))
    ;; in the background, iOS forbids GPU work: the surface waits (and keeps what is dirty)
    (define/public (can-render?) (send host can-render?))
    ;; frame pacing (as on macOS, metal-cocoa.rkt): the drawable pool gives at most one frame
    ;; per display refresh, and a blocked nextDrawable blocks every Racket thread
    (define/public (present-delay) (send host present-delay))
    (define/public (present bm [rects #f])
      (set! frame bm)
      (send host composite!))
    (define/public (activate) (send host activate-window this))
    (define/public (set-active! on?)
      (unless (eq? on? active?)
        (set! active? on?)
        (notify (if on? 'activate 'deactivate))))
    (define/public (is-active?) active?)
    (define/public (set-min-size mw mh)
      ;; (1 x 1 is reported transiently while a frame's content is rebuilt)
      (unless (or (and (= mw min-w) (= mh min-h)) (and (<= mw 1) (<= mh 1)))
        (set! min-w mw) (set! min-h mh)
        (when shown? (fit-screen!))))
    (define/public (set-max-size mw mh) (void))
    (define/public (set-cursor c) (void))
    ;; opacity (dialog animations) and input being ignored while a window fades out
    (define alpha 1.0)
    (define/public (set-alpha a) (set! alpha a) (when shown? (send host composite-soon!)))
    (define/public (get-alpha) alpha)
    (define ignore-input? #f)
    (define/public (set-ignore-input on?)
      (set! ignore-input? on?)
      (send host input-windows-changed this on?))
    (define/public (ignores-input?) ignore-input?)
    (define/public (set-text-caret x y w h) (send host set-text-caret this x y w h))
    (define/public (set-modified on?) (void))
    (define/public (minimize on?) (void))
    (define/public (maximize on?) (void))
    (define/public (is-minimized?) #f)
    (define/public (is-maximized?) #t)
    (define/public (fullscreen on?) (void))
    (define/public (is-fullscreen?) #t)
    (define/public (destroy) (show #f))))

(define host%
  (class* object% (host<%>)
    (super-new)
    (define windows null) ; shown, front first
    (define screen-w 1024)
    (define screen-h 768)
    (define scale 2.0)
    (define screen-bm #f)
    (define last-frame #f)   ; what was last presented (a window's frame or screen-bm)
    (define present-count 0)
    (define grab #f) ; window that got the last touch-down
    (define grab-button 'left)
    (define lock (make-semaphore 1))

    (define/public (get-windows) windows)
    ;; Programming-environment policy (WP13, racket-mobile #47). The runner's DrRacket calls this with the eventspace of
    ;; DrRacket's own windows: a frame of any other eventspace (the program DrRacket runs) is laid out in at most `fraction`
    ;; of the screen height, so the environment (DrRacket's window under it, with its title and status line) stays visible.
    ;; #f turns the policy off (every other app).
    (define env-es #f) (define env-fraction 0.78)
    (define/public (set-programming-environment! es [fraction 0.78]) (set! env-es es) (set! env-fraction fraction))
    (define/public (user-window-fraction w)
      (define e (and env-es (send w get-eventspace)))
      (if (and e (not (eq? e env-es))) env-fraction 1.0))
    ;; An event that is ready once the shown-window list has changed after this call, so that
    ;; a watcher (the app runner's) waits for the change instead of polling the list.
    (define change-sema (make-semaphore))
    (define/public (get-windows-change-evt) (semaphore-peek-evt change-sema))
    (define/public (get-present-count) present-count)

    ;; called in atomic mode (a frame's direct-show), so it must not block: the window list
    ;; is replaced in one step, and the screen is recomposited from a thread of its own
    (define/public (note-window win on?)
      (set! windows (let ([l (remq win windows)]) (if on? (cons win l) l)))
      (let ([old change-sema]) (set! change-sema (make-semaphore)) (semaphore-post old))
      (cond
        [on? (activate-window win)]
        [else (send win set-active! #f)
              (when (eq? grab win) (set! grab #f))
              (when (pair? windows) (activate-window (car windows)))
              (set! last-frame #f)
              (void (thread (lambda () (composite!))))]))
    ;; windows that take input: shown, not fading out (front first)
    (define/private (input-windows) (filter (lambda (w) (not (send w ignores-input?))) windows))
    (define/public (input-windows-changed win ignoring?)
      (when ignoring?
        (send win set-active! #f)
        (when (eq? grab win) (set! grab #f))
        (define l (input-windows))
        (when (pair? l) (activate-window (car l)))))
    (define/public (composite-soon!) (void (thread (lambda () (composite!)))))

    (define/public (activate-window win)
      (for ([o (in-list windows)] #:unless (eq? o win)) (send o set-active! #f))
      (send win set-active! #t))

    ;; ------------------------------------------------------------
    ;; presenting

    (define gpu? (and (not (eq? present-mode 'cpu))
                      (= 1 (app-gpu-available))))
    (define gpu-failures 0)
    ;; GPU window frames (the default with a GPU): the surfaces render with Skia on Metal into
    ;; frames on RacketHost.m's GrDirectContext, and presenting composites them on the GPU into
    ;; the drawable. Otherwise frames are CPU bitmaps, uploaded when presented (gpu?) or shown
    ;; as a CGImage.
    (define gpu-context (and gpu? (gpu-requested?) (app-gpu-context)))
    (define/public (get-present-path) (cond [(and gpu? gpu-context) 'gpu-frames] [gpu? 'gpu] [else 'cpu]))
    (define/public (make-frame-bitmap fw fh s)
      (and gpu-context (make-gpu-bitmap gpu-context fw fh #:backing-scale s)))
    (define/public (can-render?) (or (not gpu-context) (zero? (app-gpu-paused))))
    (define next-present-at 0.0)
    (define/public (present-delay)
      (if gpu? (max 0.0 (- next-present-at (current-inexact-monotonic-milliseconds))) 0.0))
    (define present-started 0.0)
    (define/private (presented!)
      ;; the next present one refresh after this one began
      (set! next-present-at (+ present-started (* 0.97 refresh-ms))))
    ;; ms per display refresh (ProMotion iPads refresh at 120 Hz)
    (define refresh-ms
      (let ([fps (or (let ([v (getenv "PLT_SKIA_IOS_FPS")]) (and v (string->number v)))
                     (app-max-fps))])
        (/ 1000.0 (if (and (real? fps) (positive? fps)) fps 60))))

    (define/public (composite!)
      (call-with-semaphore lock (lambda () (do-composite!))))

    (define/private (do-composite!)
      (define shown (for/list ([w (in-list windows)] #:when (send w get-frame)) w))
      (when ios-trace?
        (app-stage (format "composite: abandoned ~a; ~a shown ~s gpu-frames ~s paused ~a"
                           (and gpu-context (gpu-context-abandoned? gpu-context))
                           (length shown) (map (lambda (w) (send w get-title)) shown)
                           (map (lambda (w) (and gpu-context (gpu-bitmap? (send w get-frame)))) shown)
                           (app-gpu-paused))))
      (cond
        [(and gpu? gpu-context (pair? shown)
              (for/and ([w (in-list shown)]) (gpu-bitmap? (send w get-frame))))
         (set! last-frame #f)
         (cond
           [(composite-gpu! shown)
            (set! present-count (add1 present-count))
            (when (pair? shot-requests) (serve-shots! (screen-image-of shown)))]
           ;; no drawables any more: show the frames on the CPU path (they are read back)
           [(not gpu?) (composite-cpu! shown)])]
        [else (composite-cpu! shown)]))

    ;; The GPU path: each window's frame, a GPU surface, is drawn into the drawable (device
    ;; pixels, back to front; a dialog dims what is below it). Nothing is copied through the CPU.
    (define/private (composite-gpu! shown)
      (cond
        [(= 1 (app-gpu-paused)) #t] ; backgrounded: nothing may be drawn; the next expose repaints
        [else
         (set! present-started (current-inexact-monotonic-milliseconds))
         (define canvas (app-gpu-begin (exact->inexact screen-w) (exact->inexact screen-h) scale))
         (cond
           [canvas
            (set! gpu-failures 0)
            (unless gpu-frames-logged?
              (set! gpu-frames-logged? #t)
              (app-stage (format "skia host: GPU frames, composited on the GPU (~ax~a pt at ~a)" screen-w screen-h scale)))
            (for ([win (in-list (reverse shown))])
              (define-values (x y) (send win get-position))
              (define a (send win get-alpha))
              (when (send win is-dialog?)
                (fill-canvas-rect! canvas 0 0 (* scale screen-w) (* scale screen-h)
                                   (arithmetic-shift (inexact->exact (round (* 255 0.3 a))) 24)))
              (draw-gpu-bitmap! canvas (send win get-frame) (* scale x) (* scale y) a))
            (app-gpu-end)
            (presented!)
            #t]
           [else
            (set! gpu-failures (add1 gpu-failures))
            (when (gpu-failures . > . 5)
              (app-stage "skia host: no Metal drawables; presenting on the CPU path")
              (set! gpu? #f)
              (app-gpu-disable))
            #f])]))
    (define gpu-frames-logged? #f)

    (define/private (composite-cpu! shown)
      (define bm
        (cond
          ;; one full-screen window: present its frame as is
          [(and (pair? shown) (null? (cdr shown))
                (not (send (car shown) is-dialog?))
                (= 1.0 (send (car shown) get-alpha))
                (let ([f (send (car shown) get-frame)])
                  (and (not (and gpu-context (gpu-bitmap? f))) ; a GPU frame is read back by drawing it
                       (= (send f get-width) screen-w)
                       (= (send f get-height) screen-h)
                       (= (send f get-backing-scale) scale))))
           (send (car shown) get-frame)]
          [else
           (unless (and screen-bm
                        (= (send screen-bm get-width) screen-w)
                        (= (send screen-bm get-height) screen-h)
                        (= (send screen-bm get-backing-scale) scale))
             (set! screen-bm (make-bitmap screen-w screen-h #f #:backing-scale scale)))
           (define dc (send screen-bm make-dc))
           (send dc set-background (make-color 242 242 242))
           (send dc clear)
           (for ([win (in-list (reverse shown))])
             (define f (send win get-frame))
             (define-values (x y) (send win get-position))
             (define a (send win get-alpha))
             (when (send win is-dialog?)
               (send dc set-alpha 1.0)
               (send dc set-brush (make-brush #:color (make-color 0 0 0 (* 0.3 a))))
               (send dc set-pen (make-pen #:style 'transparent))
               (send dc draw-rectangle 0 0 screen-w screen-h))
             (send dc set-alpha a)
             (draw-frame dc win f x y)
             (send dc set-alpha 1.0))
           screen-bm]))
      (set! last-frame bm)
      (set! present-count (add1 present-count))
      (present-bitmap bm)
      (when (pair? shot-requests) (serve-shots! bm)))

    (define/private (present-bitmap bm)
      (define pw (inexact->exact (ceiling (* scale (send bm get-width)))))
      (define ph (inexact->exact (ceiling (* scale (send bm get-height)))))
      (define s (send bm get-cairo-surface))
      (cairo_surface_flush s)
      (define data (cairo_image_surface_get_data* s))
      (define stride (cairo_image_surface_get_stride s))
      (cond
        [(and gpu? data (present-gpu data pw ph stride)) (void)]
        [data (app-present data pw ph stride scale)]
        [else
         (define b (make-bytes (* 4 pw ph)))
         (send bm get-argb-pixels 0 0 pw ph b #f #t #:unscaled? #t)
         ;; ARGB -> BGRA
         (for ([i (in-range 0 (bytes-length b) 4)])
           (define a (bytes-ref b i)) (define r (bytes-ref b (+ i 1)))
           (define g (bytes-ref b (+ i 2))) (define bl (bytes-ref b (+ i 3)))
           (bytes-set! b i bl) (bytes-set! b (+ i 1) g)
           (bytes-set! b (+ i 2) r) (bytes-set! b (+ i 3) a))
         (app-present b pw ph (* 4 pw) scale)]))

    ;; The GPU path: the frame's pixels become an sk_image (no copy) drawn into
    ;; the Metal drawable's canvas, which Skia uploads as a texture.
    (define/private (present-gpu data pw ph stride)
      (cond
        [(= 1 (app-gpu-paused)) #t] ; backgrounded: nothing may be drawn; the next expose repaints
        [else
         (set! present-started (current-inexact-monotonic-milliseconds))
         (define canvas (app-gpu-begin (exact->inexact (/ pw scale)) (exact->inexact (/ ph scale)) scale))
         (cond
           [canvas
            (set! gpu-failures 0)
            (gpu-draw-pixels canvas data pw ph stride)
            (app-gpu-end)
            (presented!)
            #t]
           [else
            (set! gpu-failures (add1 gpu-failures))
            (when (gpu-failures . > . 5)
              (app-stage "skia host: no Metal drawables; presenting on the CPU path")
              (set! gpu? #f)
              (app-gpu-disable))
            #f])]))

    ;; screen dump (tests, the app runner's checks). The frame is written by the thread that
    ;; presents it, right after presenting (never while a window's render thread is drawing
    ;; into it): a request is left for the next present, and every window is re-exposed.
    ;; GPU frames are read back into a CPU image of the screen for it.
    (define shot-requests null) ; (cons path semaphore) ...
    (define/public (save-screen path)
      (define done (make-semaphore))
      (call-with-semaphore lock (lambda () (set! shot-requests (cons (cons path done) shot-requests))))
      (for ([w (in-list windows)]) (send w notify 'expose))
      (and (sync/timeout 5 done) #t))
    (define/private (serve-shots! bm)
      ;; with `lock` held, in the presenting thread
      (for ([r (in-list shot-requests)])
        (with-handlers ([exn:fail? void]) (send bm save-file (car r) 'png))
        (semaphore-post (cdr r)))
      (set! shot-requests null))
    (define/private (screen-image-of shown)
      (define bm (make-bitmap screen-w screen-h #f #:backing-scale scale))
      (define dc (send bm make-dc))
      (send dc set-background (make-color 242 242 242))
      (send dc clear)
      (for ([win (in-list (reverse shown))])
        (define-values (x y) (send win get-position))
        (define a (send win get-alpha))
        (when (send win is-dialog?)
          (send dc set-alpha 1.0)
          (send dc set-brush (make-brush #:color (make-color 0 0 0 (* 0.3 a))))
          (send dc set-pen (make-pen #:style 'transparent))
          (send dc draw-rectangle 0 0 screen-w screen-h))
        (send dc set-alpha a)
        (draw-frame dc win (send win get-frame) x y)
        (send dc set-alpha 1.0))
      bm)

    ;; ------------------------------------------------------------
    ;; input

    (define/private (window-at px py)
      (for/first ([win (in-list (input-windows))]
                  #:when (let-values ([(x y) (send win get-position)]
                                      [(w h) (send win get-screen-size)])
                           (and (<= x px (+ x w)) (<= y py (+ y h)))))
        win))

    (define/private (deliver win e) ((send win get-handler) e))

    (define saved-reserve #f) ; Chez's heap-reserve-ratio while memory is being given back
    (define home-handler void)
    (define/public (set-home-handler! proc) (set! home-handler proc))

    ;; handles one event from UIKit (or injected by a script)
    (define/private (handle-app-event ev)
      (define t (appevent-type ev))
      (define px (appevent-x ev))
      (define py (appevent-y ev))
      (define mods (mods-of (appevent-mods ev)))
      (define now (current-milliseconds))
      (define (mouse kind win button buttons clicks)
        (when win
          (define-values (x y) (send win get-position))
          (define z (send win get-zoom))
          (deliver win (hevent kind (/ (- px x) z) (/ (- py y) z) button buttons
                               mods #f #f #f 0 0 clicks now))))
      (cond
        [(= t EV_RESIZE)
         (define nw (max 1 (inexact->exact (floor px))))
         (define nh (max 1 (inexact->exact (floor py))))
         (define ns (appevent-dx ev))
         (unless (and (= nw screen-w) (= nh screen-h) (= ns scale))
           (set! screen-w nw) (set! screen-h nh)
           (set! scale ns)
           (for ([w (in-list windows)])
             (send w fit-screen!)
             (send w notify 'expose)))]
        [(= t EV_DOWN)
         ;; modal: touches go to the front-most window
         (set! grab (let ([l (input-windows)]) (and (pair? l) (car l))))
         (set! grab-button (if (= 1 (appevent-key ev)) 'right 'left))
         (mouse 'mouse-down grab grab-button (list grab-button) (max 1 (appevent-pad ev)))]
        [(= t EV_MOVE)
         (mouse 'mouse-move (or grab (window-at px py)) #f (if grab (list grab-button) null) 0)]
        [(= t EV_HOVER)
         (unless grab (mouse 'mouse-move (window-at px py) #f null 0))]
        [(= t EV_UP)
         (mouse 'mouse-up grab grab-button null 0)
         (set! grab #f)]
        [(= t EV_WHEEL)
         (define win (window-at px py))
         (when win
           (define-values (x y) (send win get-position))
           (define z (send win get-zoom))
           (deliver win (hevent 'wheel (/ (- px x) z) (/ (- py y) z) #f null mods #f #f #f
                                (appevent-dx ev) (appevent-dy ev) 0 now)))]
        [(or (= t EV_CHAR) (= t EV_KEY))
         (define win (let ([l (input-windows)]) (and (pair? l) (car l))))
         (when win
           (define k (if (= t EV_CHAR)
                         (let ([c (appevent-key ev)])
                           (and (not (<= #xD800 c #xDFFF)) (<= 0 c #x10FFFF) (integer->char c)))
                         (key-code (appevent-key ev))))
           (when k
             (cond
               ;; plain typed text (soft keyboard, hardware keys without Command/Control)
               [(and (= t EV_CHAR) (null? (remq 'shift (remq 'caps mods))) (not (char-iso-control? k)))
                (deliver win (hevent 'text #f #f #f null null #f #f (string k) 0 0 0 now))]
               [else
                (deliver win (hevent 'key-down #f #f #f null mods k k #f 0 0 0 now))
                (deliver win (hevent 'key-up #f #f #f null mods k k #f 0 0 0 now))])))]
        [(= t EV_HOME) (home-handler)]
        ;; the app became inactive (key 0: app switcher, background) or active again (key 1):
        ;; like a desktop app behind another one, its windows are deactivated, so focused
        ;; editors stop their caret's blink timer and nothing wakes Racket up while it waits
        [(= t EV_APPSTATE)
         (cond
           [(= 1 (appevent-key ev))
            (when saved-reserve   ; back from the background (EV_MEMORY 1/2): the heap may keep a reserve again
              (vm-eval `(heap-reserve-ratio ,saved-reserve))
              (set! saved-reserve #f))
            (define l (input-windows))
            (when (pair? l) (activate-window (car l)))]
           [else (for ([w (in-list windows)]) (send w set-active! #f))])]
        ;; memory (racket-mobile #48): the shim has freed Skia's caches, then sends key 0 (a memory
        ;; warning), 1 (the app went to the background) or 2 (a second warning within 30 s).
        ;; 0: a major GC (bitmaps' pixels are malloc'd outside the Racket heap and freed by
        ;; finalization). 1, 2: also drop the CPU screen image and, until the app is active again,
        ;; give every free heap segment back to the OS (Chez's heap-reserve-ratio 0).
        [(= t EV_MEMORY)
         (define level (appevent-key ev))
         (when (and (>= level 1) (not saved-reserve))
           (set! saved-reserve (vm-eval '(heap-reserve-ratio)))
           (vm-eval '(heap-reserve-ratio 0.0)))
         (when (>= level 1)
           (call-with-semaphore lock (lambda () (set! screen-bm #f) (set! last-frame #f))))
         (collect-garbage 'major)
         (app-stage (format "skia host: memory level ~a: major GC done, Racket heap ~a MB"
                            level (quotient (current-memory-use) 1000000)))]
        [(= t EV_MARKED)
         ;; the composition changed: its text and selection come from the shim
         (define-values (p l n) (app-marked-text))
         (define str (if p (begin0 (cast p _pointer _string/utf-8) (app-free p)) ""))
         (define win (and (pair? windows) (car windows)))
         (when win
           (deliver win (hevent 'marked l n #f null null #f #f str 0 0 0 now)))]
        [else (void)]))

    ;; scripted input: (inject! type #:key #:mods #:x #:y #:dx #:dy #:pad), as if from UIKit
    (define/public (inject! type #:key [key 0] #:mods [m 0] #:x [x 0.0] #:y [y 0.0]
                            #:dx [dx 0.0] #:dy [dy 0.0] #:pad [pad 0])
      (handle-app-event (make-appevent type key m pad (exact->inexact x) (exact->inexact y)
                                       (exact->inexact dx) (exact->inexact dy))))

    ;; UIKit's queue wakes Racket's scheduler through a pipe (app_event_fd);
    ;; without one (an older shim), a thread polls it.
    (define started? #f)
    (define/public (start!)
      (unless started?
        (set! started? #t)
        (define fd (app-event-fd))
        (define wake (and (fd . >= . 0) (unsafe-fd->evt fd 'read)))
        (define ev (make-appevent 0 0 0 0 0.0 0.0 0.0 0.0))
        (thread (lambda ()
                  (let loop ()
                    (let drain ()
                      (when (= 1 (app-wait 0.0 ev))
                        (with-handlers ([exn:fail? (lambda (e) ((error-display-handler) (exn-message e) e))])
                          (handle-app-event ev))
                        (drain)))
                    (if wake
                        (sync wake)
                        (sync/timeout 0.008 never-evt))
                    (loop))))))

    (define/public (make-window handler
                                #:title [title ""]
                                #:x [x #f] #:y [y #f] #:w [w 100] #:h [h 100]
                                #:dialog? [dialog? #f]
                                #:parent [parent #f]
                                #:style [style null]
                                #:eventspace [get-es #f])
      (new ios-window% [handler handler] [host this] [title (or title "")] [dialog? dialog?] [w w] [h h] [get-es get-es]))

    (define/public (screen-size all?) (values screen-w screen-h))
    (define/public (screen-origin all?) (values 0 0))
    (define/public (screen-count) 1)
    (define/public (backing-scale) scale)

    ;; clipboard: UIPasteboard
    (define/public (clipboard-text)
      (define p (app-clip-get))
      (and p (begin0 (cast p _pointer _string/utf-8) (app-free p))))
    (define/public (set-clipboard-text! s) (app-clip-set s))
    (define/public (clipboard-bitmap)
      (define-values (p n) (app-clip-get-png))
      (and p
           (let ([b (make-bytes n)])
             (memcpy b p n)
             (app-free p)
             (with-handlers ([exn:fail? (lambda (e) #f)])
               (read-bitmap (open-input-bytes b) 'png/alpha)))))
    (define/public (set-clipboard-bitmap! bm)
      (define o (open-output-bytes))
      (send bm save-file o 'png)
      (define b (get-output-bytes o))
      (app-clip-set-png b (bytes-length b)))
    (define/public (clipboard-change-count) (app-clip-count))

    (define/public (bell) (void))
    (define/public (has-hover?) #f)
    (define/public (mouse-position) (values 0 0 null null))
    (define/public (dark-mode?) #f)
    (define/public (reduce-motion?)
      (define f (get-ffi-obj "UIAccessibilityIsReduceMotionEnabled" #f (_fun -> _bool) (lambda () #f)))
      (and f (f)))
    (define/public (single-surface?) #t)
    (define/public (show-keyboard on?) (app-kb (if on? 1 0)))
    ;; where the text caret is (window points of the front window), for the input method's candidates
    (define/public (set-text-caret win x y w h)
      (define-values (wx wy) (if win (send win get-position) (values 0 0)))
      (define z (if win (send win get-zoom) 1.0))
      (app-set-caret (exact->inexact (+ wx (* z x))) (exact->inexact (+ wy (* z y)))
                     (exact->inexact (* z w)) (exact->inexact (* z h))))
    (define/public (wake!) (void))
    (define/public (stage! s) (app-stage s))))

;; a window's frame into the screen image at its place; a zoomed-out window's frame already
;; has the pixel size it takes on the screen (its backing scale is the screen's * zoom)
(define (draw-frame dc win f x y)
  (define z (send win get-zoom))
  (cond
    [(= z 1.0) (send dc draw-bitmap f x y)]
    [else
     (send dc set-scale z z)
     (send dc draw-bitmap f (/ x z) (/ y z))
     (send dc set-scale 1.0 1.0)]))

;; ------------------------------------------------------------
;; The GPU path draws the frame as an image into the drawable's canvas (racket/draw's
;; Skia bindings; on iOS racket/draw always runs on Skia).

(define skia-error #f)
(define skia (and (eq? (system-type 'os*) 'ios)
                  (with-handlers ([exn:fail? (lambda (e) (set! skia-error (exn-message e)) #f)])
                    (dynamic-require 'racket/draw/unsafe/skia #f)
                    (lambda (name) (dynamic-require 'racket/draw/unsafe/skia name)))))
(define-values (make-info make-sampling pixmap-new pixmap-free image-new image-unref draw-image)
  (if skia
      (values (skia 'make-sk_imageinfo) (skia 'make-sk_sampling_options)
              (skia 'sk_pixmap_new_with_params) (skia 'sk_pixmap_destructor)
              (skia 'sk_image_new_raster) (skia 'sk_image_unref) (skia 'sk_canvas_draw_image))
      (values #f #f #f #f #f #f #f)))
(define sampling (and make-sampling (make-sampling 0 #f 0.0 0.0 0 0))) ; nearest, no mipmaps

(define gpu-logged? #f)
(define (gpu-draw-pixels canvas data pw ph stride)
  (unless gpu-logged?
    (set! gpu-logged? #t)
    (app-stage (format "skia host: GPU present ~ax~a, skia bindings ~a" pw ph (or skia-error "ok"))))
  (when skia
    ;; BGRA8888 = 6, premultiplied = 2; the image wraps the pixels (no copy)
    (define pm (pixmap-new (make-info #f pw ph 6 2) data stride))
    (define img (image-new pm #f #f))
    (when img
      (draw-image canvas img 0.0 0.0 sampling #f)
      (image-unref img))
    (pixmap-free pm)))
