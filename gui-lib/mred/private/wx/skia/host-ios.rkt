#lang racket/base
;; iOS host, over the C functions exported by the UIKit shim
;; (racket-mobile/ios-app/RacketHost.m): app_wait_event, app_present,
;; app_show_keyboard. The device has one screen (`single-surface?`): every
;; frame fills it, dialogs are centered over it, and the host composites the
;; shown windows (back to front) into one screen image that it presents.
;;
;; Not yet tested on a device or simulator (see SKIA.md).
(require ffi/unsafe
         racket/class
         racket/draw
         racket/draw/unsafe/cairo
         (only-in racket/draw/private/local get-cairo-surface)
         "host.rkt"
         "../common/queue.rkt")

(provide host%)

(define-cstruct _appevent ([type _int] [key _int] [mods _int] [pad _int]
                           [x _double] [y _double] [dx _double] [dy _double]))

(define (ffi name type [fail #f])
  (get-ffi-obj name #f type (lambda () (or fail (lambda args (error name "not available in this executable"))))))

(define app-wait (ffi "app_wait_event" (_fun _double _appevent-pointer -> _int)
                      (lambda (t e) 0)))
(define app-present (ffi "app_present" (_fun _pointer _int _int _int _double -> _void)
                         (lambda args (void))))
(define app-kb (ffi "app_show_keyboard" (_fun _int -> _void) (lambda (on) (void))))

(define EV_DOWN 1) (define EV_MOVE 2) (define EV_UP 3) (define EV_CHAR 4)
(define EV_KEY 5) (define EV_WHEEL 6) (define EV_RESIZE 7)
(define (mods-of m)
  (append (if (positive? (bitwise-and m 1)) '(shift) null)
          (if (positive? (bitwise-and m 2)) '(meta) null)
          (if (positive? (bitwise-and m 4)) '(control) null)
          (if (positive? (bitwise-and m 8)) '(alt) null)))
(define (key-code k)
  (case k
    [(1) #\backspace] [(2) #\return] [(3) #\tab] [(4) 'left] [(5) 'right]
    [(6) 'up] [(7) 'down] [(8) 'escape] [(9) #\rubout] [(10) 'home] [else 'end]))

(define ios-window%
  (class* object% (host-window<%>)
    (init-field handler host [title ""] [dialog? #f] [w 100] [h 100])
    (super-new)
    (define shown? #f)
    (define active? #f)
    (define frame #f)
    (define x 0) (define y 0)

    (define/public (get-handler) handler)
    (define/public (is-dialog?) dialog?)
    (define/public (get-frame) frame)
    (define/public (fit-screen!)
      ;; frames fill the screen; dialogs keep their size, centered
      (define-values (sw sh) (send host screen-size #t))
      (cond
        [dialog?
         (set! x (max 0 (quotient (- sw w) 2)))
         (set! y (max 0 (quotient (- sh h) 2)))]
        [else
         (unless (and (= w sw) (= h sh) (= x 0) (= y 0))
           (set! x 0) (set! y 0) (set! w sw) (set! h sh)
           (notify 'resize))]))

    (define/public (notify kind)
      (handler (hevent kind 0 0 #f null null #f #f #f 0 0 0 (current-milliseconds))))

    (define/public (show on?)
      (unless (eq? shown? (and on? #t))
        (set! shown? (and on? #t))
        (send host note-window this on?)
        (when on? (fit-screen!) (notify 'expose))))
    (define/public (is-shown?) shown?)
    (define/public (set-title s) (set! title s))
    (define/public (set-client-size nw nh)
      (set! w nw) (set! h nh)
      (fit-screen!))
    (define/public (get-client-size) (values w h))
    (define/public (set-position nx ny) (void))
    (define/public (get-position) (values x y))
    (define/public (get-backing-scale) (send host backing-scale))
    (define/public (present bm)
      (set! frame bm)
      (send host composite!))
    (define/public (activate) (send host activate-window this))
    (define/public (set-active! on?)
      (unless (eq? on? active?)
        (set! active? on?)
        (notify (if on? 'activate 'deactivate))))
    (define/public (is-active?) active?)
    (define/public (set-min-size mw mh) (void))
    (define/public (set-max-size mw mh) (void))
    (define/public (set-cursor c) (void))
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
    (define screen-w 1024.0)
    (define screen-h 768.0)
    (define scale 2.0)
    (define screen-bm #f)
    (define clip-text #f)
    (define grab #f) ; window that got the last touch-down

    (define/public (note-window win on?)
      (set! windows (remq win windows))
      (cond
        [on? (set! windows (cons win windows))
             (activate-window win)]
        [else (send win set-active! #f)
              (when (pair? windows) (activate-window (car windows)))
              (composite!)]))
    (define/public (activate-window win)
      (for ([o (in-list windows)] #:unless (eq? o win)) (send o set-active! #f))
      (send win set-active! #t))

    (define/public (composite!)
      (define pw (inexact->exact (ceiling (* scale screen-w))))
      (define ph (inexact->exact (ceiling (* scale screen-h))))
      (unless (and screen-bm (= (send screen-bm get-width) (inexact->exact (ceiling screen-w)))
                   (= (send screen-bm get-height) (inexact->exact (ceiling screen-h))))
        (set! screen-bm (make-bitmap (inexact->exact (ceiling screen-w))
                                     (inexact->exact (ceiling screen-h)) #f
                                     #:backing-scale scale)))
      (define dc (send screen-bm make-dc))
      (send dc clear)
      (for ([win (in-list (reverse windows))])
        (define f (send win get-frame))
        (when f
          (define-values (x y) (send win get-position))
          (when (send win is-dialog?)
            (send dc set-brush (make-brush #:color (make-color 0 0 0 0.33)))
            (send dc set-pen (make-pen #:style 'transparent))
            (send dc draw-rectangle 0 0 screen-w screen-h))
          (send dc draw-bitmap f x y)))
      (define s (send screen-bm get-cairo-surface))
      (cairo_surface_flush s)
      (define data (cairo_image_surface_get_data* s))
      (if data
          (app-present data pw ph (cairo_image_surface_get_stride s) scale)
          (let ([b (make-bytes (* 4 pw ph))])
            (send screen-bm get-argb-pixels 0 0 pw ph b #f #t #:unscaled? #t)
            ;; ARGB -> BGRA
            (for ([i (in-range 0 (bytes-length b) 4)])
              (define a (bytes-ref b i)) (define r (bytes-ref b (+ i 1)))
              (define g (bytes-ref b (+ i 2))) (define bl (bytes-ref b (+ i 3)))
              (bytes-set! b i bl) (bytes-set! b (+ i 1) g)
              (bytes-set! b (+ i 2) r) (bytes-set! b (+ i 3) a))
            (app-present b pw ph (* 4 pw) scale))))

    (define/private (window-at px py)
      (for/first ([win (in-list windows)]
                  #:when (let-values ([(x y) (send win get-position)]
                                      [(w h) (send win get-client-size)])
                           (and (<= x px (+ x w)) (<= y py (+ y h)))))
        win))

    (define/private (deliver win e) ((send win get-handler) e))

    (define ev (make-appevent 0 0 0 0 0.0 0.0 0.0 0.0))
    (define/private (handle-app-event)
      (define t (appevent-type ev))
      (define px (appevent-x ev))
      (define py (appevent-y ev))
      (define now (current-milliseconds))
      (define (mouse kind win)
        (when win
          (define-values (x y) (send win get-position))
          (deliver win (hevent kind (- px x) (- py y) 'left
                               (if (eq? kind 'mouse-up) null '(left))
                               null #f #f #f 0 0 1 now))))
      (cond
        [(= t EV_RESIZE)
         (set! screen-w px) (set! screen-h py)
         (set! scale (appevent-dx ev))
         (for ([w (in-list windows)]) (send w fit-screen!))
         (composite!)]
        [(= t EV_DOWN)
         ;; modal: touches go to the front-most window
         (set! grab (and (pair? windows) (car windows)))
         (mouse 'mouse-down grab)]
        [(= t EV_MOVE) (mouse 'mouse-move (or grab (window-at px py)))]
        [(= t EV_UP) (mouse 'mouse-up grab) (set! grab #f)]
        [(= t EV_WHEEL)
         (define win (window-at px py))
         (when win
           (define-values (x y) (send win get-position))
           (deliver win (hevent 'wheel (- px x) (- py y) #f null null #f #f #f
                                (appevent-dx ev) (appevent-dy ev) 0 now)))]
        [(or (= t EV_CHAR) (= t EV_KEY))
         (define win (and (pair? windows) (car windows)))
         (when win
           (define k (if (= t EV_CHAR)
                         (let ([c (appevent-key ev)])
                           (and (not (<= #xD800 c #xDFFF)) (<= c #x10FFFF) (integer->char c)))
                         (key-code (appevent-key ev))))
           (when k
             (define mods (mods-of (appevent-mods ev)))
             (deliver win (hevent 'key-down #f #f #f null mods k k #f 0 0 0 now))
             (deliver win (hevent 'key-up #f #f #f null mods k k #f 0 0 0 now))))]
        [else (void)]))

    ;; The shim's queue cannot wake Racket's scheduler, so a thread polls it.
    (define started? #f)
    (define/public (start!)
      (unless started?
        (set! started? #t)
        (thread (lambda ()
                  (let loop ()
                    (let drain ()
                      (when (= 1 (app-wait 0.0 ev))
                        (handle-app-event)
                        (drain)))
                    (sync/timeout 0.008 never-evt)
                    (loop))))))

    (define/public (make-window handler
                                #:title [title ""]
                                #:x [x #f] #:y [y #f] #:w [w 100] #:h [h 100]
                                #:dialog? [dialog? #f]
                                #:parent [parent #f]
                                #:style [style null])
      (new ios-window% [handler handler] [host this] [title title] [dialog? dialog?] [w w] [h h]))

    (define/public (screen-size all?) (values (inexact->exact (floor screen-w))
                                              (inexact->exact (floor screen-h))))
    (define/public (screen-origin all?) (values 0 0))
    (define/public (screen-count) 1)
    (define/public (backing-scale) scale)
    (define/public (clipboard-text) clip-text)
    (define/public (set-clipboard-text! s) (set! clip-text s))
    (define/public (clipboard-bitmap) #f)
    (define/public (set-clipboard-bitmap! bm) (void))
    (define/public (bell) (void))
    (define/public (has-hover?) #f)
    (define/public (mouse-position) (values 0 0 null null))
    (define/public (dark-mode?) #f)
    (define/public (single-surface?) #t)
    (define/public (show-keyboard on?) (app-kb (if on? 1 0)))
    (define/public (wake!) (void))))
