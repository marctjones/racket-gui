#lang racket/base
;; Input for metrics-scenarios.rkt on Linux: GdkEvents for a GtkWindow found by its title,
;; for racket/gui's native gtk backend and for the skia platform's GTK host (both are GTK
;; windows). `send-event!` dispatches at once with gtk_main_do_event (as GDK's own event
;; dispatch does); `post-event!` queues with gdk_event_put. Pointer events go to the
;; innermost GdkWindow under the point, in its coordinates (what GDK's routing gives real
;; events); key events to the toplevel, which GTK passes to its focus widget.
;; Same interface as metrics-input-cocoa.rkt (event type and key-code arguments are the
;; NSEvent ones that metrics-scenarios.rkt passes).
(require ffi/unsafe
         ffi/unsafe/atomic
         ffi/unsafe/try-atomic)
(provide ns-window mouse-event key-event send-event! post-event! type-key! PAGE-DOWN)

(define gtk-lib (ffi-lib "libgtk-3" '("0" "")))
(define gdk-lib (ffi-lib "libgdk-3" '("0" "")))
(define gobj-lib (ffi-lib "libgobject-2.0" '("0" "")))
(define glib-lib (ffi-lib "libglib-2.0" '("0" "")))
(define-syntax-rule (defc lib name type) (define name (get-ffi-obj 'name lib type)))
(define-syntax-rule (atomically e ...) (begin (start-atomic) (begin0 (let () e ...) (end-atomic))))

(define-cstruct _GList ([data _pointer] [next _pointer] [prev _pointer]))
(defc gtk-lib gtk_window_list_toplevels (_fun -> _pointer))
(defc gtk-lib gtk_window_get_title (_fun _pointer -> _string/utf-8))
(defc gtk-lib gtk_widget_get_visible (_fun _pointer -> _bool))
(defc gtk-lib gtk_widget_get_window (_fun _pointer -> _pointer))
(defc gtk-lib gtk_main_do_event (_fun _pointer -> _void))
(defc glib-lib g_list_free (_fun _pointer -> _void))
(defc gobj-lib g_object_ref (_fun _pointer -> _pointer))
(defc gdk-lib gdk_window_get_children (_fun _pointer -> _pointer))
(defc gdk-lib gdk_window_is_visible (_fun _pointer -> _bool))
(defc gdk-lib gdk_window_get_position (_fun _pointer (x : (_ptr o _int)) (y : (_ptr o _int)) -> _void -> (values x y)))
(defc gdk-lib gdk_window_get_width (_fun _pointer -> _int))
(defc gdk-lib gdk_window_get_height (_fun _pointer -> _int))
(defc gdk-lib gdk_event_new (_fun _int -> _pointer))
(defc gdk-lib gdk_event_free (_fun _pointer -> _void))
(defc gdk-lib gdk_event_put (_fun _pointer -> _void))
(defc gdk-lib gdk_event_set_device (_fun _pointer _pointer -> _void))
(defc gdk-lib gdk_display_get_default (_fun -> _pointer))
(defc gdk-lib gdk_display_get_default_seat (_fun _pointer -> _pointer))
(defc gdk-lib gdk_seat_get_pointer (_fun _pointer -> _pointer))
(defc gdk-lib gdk_seat_get_keyboard (_fun _pointer -> _pointer))
(defc gdk-lib gdk_unicode_to_keyval (_fun _uint32 -> _uint))
(defc gdk-lib gdk_keymap_get_default (_fun -> _pointer))
(defc gdk-lib gdk_keymap_get_entries_for_keyval
  (_fun _pointer _uint (keys : (_ptr o _pointer)) (n : (_ptr o _int)) -> (ok? : _bool) -> (values (and ok? keys) n)))
(defc glib-lib g_free (_fun _pointer -> _void))

(define (glist->list gl)
  (let loop ([p gl] [acc null])
    (if p
        (let ([n (ptr-ref p _GList)]) (loop (GList-next n) (cons (GList-data n) acc)))
        (reverse acc))))

(define (ns-window title #:prefix? [prefix? #f])
  (atomically
   (define gl (gtk_window_list_toplevels))
   (begin0
     (for/or ([w (in-list (glist->list gl))])
       (define t (gtk_window_get_title w))
       (and t
            (if prefix?
                (and (>= (string-length t) (string-length title))
                     (equal? (substring t 0 (string-length title)) title))
                (equal? t title))
            (gtk_widget_get_visible w)
            w))
     (when gl (g_list_free gl)))))

;; the innermost visible GdkWindow of `gw` containing x, y (gw's coordinates): (values w x y)
(define (window-at gw x y)
  (define kids (let ([gl (gdk_window_get_children gw)])
                 (begin0 (reverse (glist->list gl)) ; topmost first
                         (when gl (g_list_free gl)))))
  (or (for/or ([k (in-list kids)])
        (and (gdk_window_is_visible k)
             (let-values ([(kx ky) (gdk_window_get_position k)])
               (and (<= kx x) (< x (+ kx (gdk_window_get_width k)))
                    (<= ky y) (< y (+ ky (gdk_window_get_height k)))
                    (call-with-values (lambda () (window-at k (- x kx) (- y ky))) list)))))
      (list gw x y)))

(define GDK_KEY_PRESS 8) (define GDK_KEY_RELEASE 9)
(define GDK_BUTTON_PRESS 4) (define GDK_BUTTON_RELEASE 7)
(define GDK_BUTTON1_MASK (arithmetic-shift 1 8)) (define GDK_BUTTON3_MASK (arithmetic-shift 1 10))
(define PTR (ctype-sizeof _pointer))
;; GdkEventAny: type (int), window, send_event (gint8)
(define (set-any! ev gw)
  (ptr-set! ev _pointer 1 (g_object_ref gw))
  (ptr-set! ev _int8 (* 2 PTR) 1))
(define (now32) (bitwise-and (current-milliseconds) #xFFFFFFFF))
(define (seat) (gdk_display_get_default_seat (gdk_display_get_default)))

;; GdkEventButton: type window send_event time(u32) x y (doubles) axes state(uint) button(uint) device ...
(define-cstruct _GdkEventButton ([type _int] [window _pointer] [send_event _int8] [time _uint32]
                                 [x _double] [y _double] [axes _pointer] [state _uint] [button _uint]
                                 [device _pointer] [x_root _double] [y_root _double]))
;; GdkEventKey: type window send_event time state keyval length string hardware_keycode group is_modifier
(define-cstruct _GdkEventKey ([type _int] [window _pointer] [send_event _int8] [time _uint32]
                              [state _uint] [keyval _uint] [length _int] [string _pointer]
                              [hardware_keycode _uint16] [group _uint8] [is_modifier _uint8]))

;; NSEvent types: 1 left down, 2 left up, 3 right down, 4 right up
(define (mouse-event win type x y)
  (lambda ()
    (define-values (gw lx ly) (apply values (window-at (gtk_widget_get_window win) x y)))
    (define down? (memv type '(1 3)))
    (define right? (memv type '(3 4)))
    (define ev (gdk_event_new (if down? GDK_BUTTON_PRESS GDK_BUTTON_RELEASE)))
    (set-any! ev gw)
    (define b (cast ev _pointer _GdkEventButton-pointer))
    (set-GdkEventButton-time! b (now32))
    (set-GdkEventButton-x! b (exact->inexact lx))
    (set-GdkEventButton-y! b (exact->inexact ly))
    (set-GdkEventButton-button! b (if right? 3 1))
    (set-GdkEventButton-state! b (if down? 0 (if right? GDK_BUTTON3_MASK GDK_BUTTON1_MASK)))
    (define p (gdk_seat_get_pointer (seat)))
    (when p (gdk_event_set_device ev p))
    ev))

(define PAGE-DOWN (string (integer->char #xF72D)))
(define (chars->keyval s)
  (define c (string-ref s 0))
  (case (char->integer c)
    [(13 10) #xff0d]       ; Return
    [(27) #xff1b]          ; Escape
    [(9) #xff09]           ; Tab
    [(8 127) #xff08]       ; BackSpace
    [(#xF72D) #xff56]      ; NSPageDownFunctionKey -> Page_Down
    [(#xF72C) #xff55]      ; NSPageUpFunctionKey -> Page_Up
    [else (gdk_unicode_to_keyval (char->integer c))]))
(define (hardware-code kv)
  (define-values (keys n) (gdk_keymap_get_entries_for_keyval (gdk_keymap_get_default) kv))
  (cond [(and keys (positive? n)) (begin0 (ptr-ref keys _uint 0) (g_free keys))]
        [else 0]))

;; type: 10 key down, 11 key up (NSEvent); code and flags (macOS) are not used
(define (key-event win chars code [type 10] [flags 0])
  (lambda ()
    (define kv (chars->keyval chars))
    (define ev (gdk_event_new (if (= type 11) GDK_KEY_RELEASE GDK_KEY_PRESS)))
    (set-any! ev (gtk_widget_get_window win))
    (define k (cast ev _pointer _GdkEventKey-pointer))
    (set-GdkEventKey-time! k (now32))
    (set-GdkEventKey-keyval! k kv)
    (set-GdkEventKey-hardware_keycode! k (hardware-code kv))
    (define kb (gdk_seat_get_keyboard (seat)))
    (when kb (gdk_event_set_device ev kb))
    ev))

;; dispatched now, like GDK's own dispatch of an event read from the display connection
(define (send-event! win mk)
  (start-atomic)
  (define ev (mk))
  (call-as-nonatomic-retry-point (lambda () (gtk_main_do_event ev)))
  (gdk_event_free ev)
  (end-atomic))
;; queued: handled when GTK's queue is next processed
(define (post-event! mk)
  (atomically-put mk))
(define (atomically-put mk)
  (start-atomic)
  (define ev (mk))
  (gdk_event_put ev)
  (gdk_event_free ev)
  (end-atomic))

(define (type-key! win c [code 0])
  (define str (if (char? c) (string c) c))
  (send-event! win (key-event win str code))
  (send-event! win (key-event win str code 11)))
