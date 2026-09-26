#lang racket/base
;; Linux host (GTK 3 as the window provider only, on Wayland or X11): one GtkWindow per
;; top-level window, holding one GtkDrawingArea. GTK draws nothing of the content: the
;; drawing area's "draw" handler paints the frame the surface presented (a CPU raster, kept
;; in a libcairo image surface owned by the window) clipped to the invalidated region.
;; Input, focus, size and state changes of the GTK widgets become `hevent`s.
;;
;; Event loop: wx/gtk/queue.rkt's integration is reused as is (gtk_init, GLib's poll fds
;; as Racket scheduler wake-ups, a pump thread that runs `gtk_main_iteration` in atomic
;; mode). Our widgets are not wx/gtk widgets, so its dispatcher hands every GdkEvent
;; straight to `gtk_main_do_event`; the signal handlers below run in atomic mode and only
;; translate the event and call the window's handler (which queues work into the frame's
;; eventspace, see surface.rkt).
;;
;; Coordinates: GTK's logical pixels. An optional interface scale `ui-scale`
;; (PLT_DISPLAY_BACKING_SCALE or GNOME's text-scaling-factor, as for the gtk platform)
;; makes one Racket point `ui-scale` logical pixels; the frame bitmap has
;; ui-scale * (GTK's integer window scale) pixels per point, which is one bitmap pixel per
;; device pixel of the window's buffer, so presenting never resamples.
(require ffi/unsafe
         ffi/unsafe/define
         ffi/unsafe/atomic
         racket/class
         racket/draw
         net/uri-codec
         (prefix-in sel: racket/draw/unsafe/cairo) ; the frame bitmap's backend (libcairo or the Skia shim)
         (only-in racket/draw/private/local get-cairo-surface)
         "host.rkt"
         "../../lock.rkt"
         "../gtk/utils.rkt"
         "../gtk/types.rkt"
         "../gtk/const.rkt"
         "../gtk/keycode.rkt"
         "../gtk/keymap.rkt"
         "../gtk/resolution.rkt"
         (only-in "../gtk/pixbuf.rkt" bitmap->pixbuf _GdkPixbuf)
         (only-in "../gtk/queue.rkt" gtk-start-event-pump wayland?))

(provide host%
         gtk-window%
         ;; for tests:
         uri-list->paths)

;; ------------------------------------------------------------
;; libcairo itself, for the cairo_t that GTK's "draw" signal passes (under
;; PLT_DRAW_BACKEND=skia, racket/draw/unsafe/cairo is the Skia shim, not libcairo)

(define cairo-lib (ffi-lib "libcairo" '("2" "")))
(define-ffi-definer define-cairo cairo-lib)
(define-cairo cairo_image_surface_create (_fun _int _int _int -> _pointer))
(define-cairo cairo_image_surface_get_data (_fun _pointer -> _pointer))
(define-cairo cairo_image_surface_get_stride (_fun _pointer -> _int))
(define-cairo cairo_surface_flush (_fun _pointer -> _void))
(define-cairo cairo_surface_mark_dirty (_fun _pointer -> _void))
(define-cairo cairo_surface_destroy (_fun _pointer -> _void))
(define-cairo cairo_surface_set_device_scale (_fun _pointer _double _double -> _void))
(define-cairo cairo_set_source_surface (_fun _pointer _pointer _double _double -> _void))
(define-cairo cairo_paint (_fun _pointer -> _void))
(define CAIRO_FORMAT_ARGB32 0)

;; ------------------------------------------------------------
;; GTK / GDK

(define-gtk gtk_window_new (_fun _int -> _GtkWidget))
(define-gtk gtk_window_set_title (_fun _GtkWidget _string -> _void))
(define-gtk gtk_window_get_title (_fun _GtkWidget -> _string))
(define-gtk gtk_window_resize (_fun _GtkWidget _int _int -> _void))
(define-gtk gtk_window_set_default_size (_fun _GtkWidget _int _int -> _void))
(define-gtk gtk_window_move (_fun _GtkWidget _int _int -> _void))
(define-gtk gtk_window_get_position (_fun _GtkWidget (x : (_ptr o _int)) (y : (_ptr o _int))
                                          -> _void -> (values x y)))
(define-gtk gtk_window_present (_fun _GtkWidget -> _void))
(define-gtk gtk_window_set_type_hint (_fun _GtkWidget _int -> _void))
(define-gtk gtk_window_set_decorated (_fun _GtkWidget _gboolean -> _void))
(define-gtk gtk_window_set_resizable (_fun _GtkWidget _gboolean -> _void))
(define-gtk gtk_window_set_keep_above (_fun _GtkWidget _gboolean -> _void))
(define-gtk gtk_window_set_accept_focus (_fun _GtkWidget _gboolean -> _void))
(define-gtk gtk_window_set_focus_on_map (_fun _GtkWidget _gboolean -> _void))
(define-gtk gtk_window_iconify (_fun _GtkWidget -> _void))
(define-gtk gtk_window_deiconify (_fun _GtkWidget -> _void))
(define-gtk gtk_window_maximize (_fun _GtkWidget -> _void))
(define-gtk gtk_window_unmaximize (_fun _GtkWidget -> _void))
(define-gtk gtk_window_fullscreen (_fun _GtkWidget -> _void))
(define-gtk gtk_window_unfullscreen (_fun _GtkWidget -> _void))
(define-gtk gtk_window_set_geometry_hints (_fun _GtkWidget _pointer _pointer _int -> _void))
(define-gtk gtk_drawing_area_new (_fun -> _GtkWidget))
(define-gtk gtk_container_add (_fun _GtkWidget _GtkWidget -> _void))
(define-gtk gtk_widget_show_all (_fun _GtkWidget -> _void))
(define-gtk gtk_widget_hide (_fun _GtkWidget -> _void))
(define-gtk gtk_widget_realize (_fun _GtkWidget -> _void))
(define-gtk gtk_widget_set_can_focus (_fun _GtkWidget _gboolean -> _void))
(define-gtk gtk_widget_grab_focus (_fun _GtkWidget -> _void))
(define-gtk gtk_widget_add_events (_fun _GtkWidget _int -> _void))
(define-gtk gtk_widget_get_window (_fun _GtkWidget -> _GdkWindow))
(define-gtk gtk_widget_get_scale_factor (_fun _GtkWidget -> _int))
(define-gtk gtk_widget_get_allocated_width (_fun _GtkWidget -> _int))
(define-gtk gtk_widget_get_allocated_height (_fun _GtkWidget -> _int))
(define-gtk gtk_widget_queue_draw_area (_fun _GtkWidget _int _int _int _int -> _void))
(define-gtk gtk_widget_queue_draw (_fun _GtkWidget -> _void))
(define-gtk gtk_widget_set_opacity (_fun _GtkWidget _double -> _void))
(define-gtk gtk_settings_get_default (_fun -> _pointer))
(define-gobj g_object_get_bool (_fun #:varargs-after 2 _pointer _string (v : (_ptr o _int)) (_pointer = #f)
                                     -> _void -> (not (zero? v)))
  #:c-id g_object_get)
(define-gtk gtk_main_do_event (_fun _pointer -> _void))
(define-gtk gtk_drag_dest_set (_fun _GtkWidget _int (_pointer = #f) (_int = 0) _int -> _void))
(define-gtk gtk_drag_dest_add_uri_targets (_fun _GtkWidget -> _void))
(define-gtk gtk_selection_data_get_data (_fun _pointer -> _pointer))
(define-gtk gtk_selection_data_get_length (_fun _pointer -> _int))

(define-gdk gdk_keyval_to_unicode (_fun _uint -> _uint32))
(define-gdk gdk_unicode_to_keyval (_fun _uint32 -> _uint))
(define-gdk gdk_display_get_default (_fun -> _GdkDisplay))
(define-gdk gdk_display_beep (_fun _GdkDisplay -> _void))
(define-gdk gdk_display_get_n_monitors (_fun _GdkDisplay -> _int))
(define-gdk gdk_display_get_monitor (_fun _GdkDisplay _int -> _pointer))
(define-gdk gdk_display_get_primary_monitor (_fun _GdkDisplay -> _pointer))
(define-gdk gdk_monitor_get_geometry (_fun _pointer _GdkRectangle-pointer -> _void))
(define-gdk gdk_monitor_get_workarea (_fun _pointer _GdkRectangle-pointer -> _void))
(define-gdk gdk_monitor_get_scale_factor (_fun _pointer -> _int))
(define-gdk gdk_display_get_default_seat (_fun _GdkDisplay -> _pointer))
(define-gdk gdk_seat_get_pointer (_fun _pointer -> _pointer))
(define-gdk gdk_seat_get_keyboard (_fun _pointer -> _pointer))
(define-gdk gdk_device_get_position (_fun _pointer _pointer (x : (_ptr o _int)) (y : (_ptr o _int))
                                          -> _void -> (values x y)))
(define-gdk gdk_cursor_new_from_name (_fun _GdkDisplay _string -> _pointer))
(define-gdk gdk_cursor_new_from_pixbuf (_fun _GdkDisplay _GdkPixbuf _int _int -> _pointer))
(define-gdk gdk_window_set_cursor (_fun _GdkWindow _pointer -> _void))
(define-gdk gdk_event_new (_fun _int -> _pointer))
(define-gdk gdk_event_free (_fun _pointer -> _void))
(define-gdk gdk_event_set_device (_fun _pointer _pointer -> _void))
(define-gdk gdk_event_get_scroll_deltas (_fun _pointer (dx : (_ptr o _double)) (dy : (_ptr o _double))
                                              -> _gboolean -> (values dx dy)))
(define-gdk gdk_keymap_get_default (_fun -> _pointer))
(define-gdk gdk_keymap_get_entries_for_keyval (_fun _pointer _uint (keys : (_ptr o _pointer)) (n : (_ptr o _int))
                                                    -> (ok? : _gboolean) -> (values (and ok? keys) n)))

(define-gobj g_object_ref (_fun _pointer -> _pointer))
(define-gobj g_object_unref (_fun _pointer -> _void))
(define-glib g_free (_fun _pointer -> _void))
(define-glib g_main_context_wakeup (_fun _pointer -> _void))

(define _GtkIMContext _GtkWidget)
(define-gtk gtk_im_multicontext_new (_fun -> _GtkIMContext))
(define-gtk gtk_im_context_set_use_preedit (_fun _GtkIMContext _gboolean -> _void))
(define-gtk gtk_im_context_focus_in (_fun _GtkIMContext -> _void))
(define-gtk gtk_im_context_focus_out (_fun _GtkIMContext -> _void))
(define-gtk gtk_im_context_reset (_fun _GtkIMContext -> _void))
(define-gtk gtk_im_context_filter_keypress (_fun _GtkIMContext _pointer -> _gboolean))
(define-gtk gtk_im_context_set_client_window (_fun _GtkIMContext _GdkWindow -> _void))
(define-gtk gtk_im_context_set_cursor_location (_fun _GtkIMContext _GdkRectangle-pointer -> _void))
(define-gtk gtk_im_context_get_preedit_string (_fun _GtkIMContext (s : (_ptr o _pointer))
                                                    (attrs : (_ptr o _pointer)) (pos : (_ptr o _int))
                                                    -> _void -> (values s attrs pos)))
(define pango-lib (ffi-lib "libpango-1.0" '("0" "")))
(define pango_attr_list_unref (get-ffi-obj "pango_attr_list_unref" pango-lib (_fun _pointer -> _void)))

(define _GtkClipboard _pointer)
(define-gdk gdk_atom_intern (_fun _string _gboolean -> _GdkAtom))
(define-gtk gtk_clipboard_get (_fun _GdkAtom -> _GtkClipboard))
(define-gtk gtk_clipboard_set_text (_fun _GtkClipboard _string/utf-8 _int -> _void))
(define-gtk gtk_clipboard_set_image (_fun _GtkClipboard _GdkPixbuf -> _void))
(define-gdk_pixbuf gdk_pixbuf_save_to_buffer (_fun _pointer (buf : (_ptr o _pointer)) (len : (_ptr o _size))
                                                   _string (_pointer = #f) (_pointer = #f)
                                                   -> (ok? : _gboolean) -> (and ok? (cons buf len)))
  #:c-id gdk_pixbuf_save_to_buffer)

(define-cstruct _GdkEventWindowState ([type _int] [window _pointer] [send_event _byte]
                                      [changed_mask _uint] [new_window_state _uint]))
(define-cstruct _GdkGeometry ([min_width _int] [min_height _int] [max_width _int] [max_height _int]
                              [base_width _int] [base_height _int] [width_inc _int] [height_inc _int]
                              [min_aspect _double] [max_aspect _double] [win_gravity _int]))
(define-cstruct _GdkKeymapKey ([keycode _uint] [group _int] [level _int]))

(define GDK_WINDOW_STATE_ICONIFIED 2)
(define GDK_WINDOW_STATE_MAXIMIZED 4)
(define GDK_WINDOW_STATE_FULLSCREEN 16)
(define GDK_HINT_MIN_SIZE 2)
(define GDK_HINT_MAX_SIZE 4)
(define GDK_WINDOW_TYPE_HINT_DIALOG 1)
(define GDK_DELETE 0)
(define GDK_FOCUS_CHANGE 12)
(define GDK_BUTTON_RELEASE 7)
(define GDK_KEY_RELEASE 9)
(define GDK_CROSSING_NORMAL 0)

;; one Racket point = ui-scale logical pixels (1.0 unless configured, see resolution.rkt)
(define ui-scale (let ([s (get-interface-scale-factor 0)]) (if (and (real? s) (positive? s)) s 1.0)))
;; logical pixels -> points: exact integers, as racket/gui expects of positions and sizes
;; (and as the headless host gives); pointer coordinates lose their subpixel part
(define (->pt v) (inexact->exact (floor (/ v ui-scale))))
(define (->px v) (* v ui-scale))

;; PLT_SKIA_NO_ACTIVATE=1 (tests, benchmarks): windows never take the keyboard focus
(define no-activate? (equal? (getenv "PLT_SKIA_NO_ACTIVATE") "1"))

;; ------------------------------------------------------------
;; widget -> window object (the signal handlers get the widget)

(define owners (make-hash))
(define (ptr-key p) (cast p _pointer _intptr))
(define (owner-of w) (hash-ref owners (ptr-key w) #f))

;; ------------------------------------------------------------
;; input translation

;; Key-event modifier semantics of the gtk platform (window.rkt, do-key-event): Alt (Mod1)
;; is 'meta (framework's "m:" shortcuts) and GDK's Meta is 'alt. (The gtk platform's mouse
;; events swap the two; the skia platform uses one list for both, with the key semantics.)
(define (mods-of state)
  (define (bit m s) (if (zero? (bitwise-and state m)) null (list s)))
  (append (bit GDK_SHIFT_MASK 'shift)
          (bit GDK_CONTROL_MASK 'control)
          (bit GDK_MOD1_MASK 'meta)
          (bit GDK_META_MASK 'alt)
          (bit GDK_LOCK_MASK 'caps)))
(define (buttons-of state)
  (append (if (zero? (bitwise-and state GDK_BUTTON1_MASK)) null '(left))
          (if (zero? (bitwise-and state GDK_BUTTON3_MASK)) null '(right))
          (if (zero? (bitwise-and state GDK_BUTTON2_MASK)) null '(middle))))
(define (button-sym n) (case n [(1) 'left] [(3) 'right] [(2) 'middle] [else #f]))

(define (keyval->code kv)
  (or (map-key-code kv)
      (let ([u (gdk_keyval_to_unicode kv)])
        (and (positive? u)
             (or (< u #xD800) (< #xDFFF u #x110000))
             (integer->char u)))))

(define (hev kind x y #:button [button #f] #:buttons [buttons null] #:mods [mods null]
             #:key [key #f] #:other [other #f] #:text [text #f] #:dx [dx 0] #:dy [dy 0]
             #:time [time (current-milliseconds)])
  (hevent kind x y button buttons mods key other text dx dy 1 time))

(define-signal-handler connect-button-press "button-press-event"
  (_fun _GtkWidget _GdkEventButton-pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o on-button e #t))) #t))
(define-signal-handler connect-button-release "button-release-event"
  (_fun _GtkWidget _GdkEventButton-pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o on-button e #f))) #t))
(define-signal-handler connect-motion "motion-notify-event"
  (_fun _GtkWidget _GdkEventMotion-pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o on-motion e))) #t))
(define-signal-handler connect-leave "leave-notify-event"
  (_fun _GtkWidget _GdkEventCrossing-pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o on-leave e))) #t))
(define-signal-handler connect-scroll "scroll-event"
  (_fun _GtkWidget _pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o on-scroll e))) #t))
(define-signal-handler connect-key-press "key-press-event"
  (_fun _GtkWidget _GdkEventKey-pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (if o (send o on-key e #t) #f))))
(define-signal-handler connect-key-release "key-release-event"
  (_fun _GtkWidget _GdkEventKey-pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (if o (send o on-key e #f) #f))))
(define-signal-handler connect-focus-in "focus-in-event"
  (_fun _GtkWidget _pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o on-focus #t))) #f))
(define-signal-handler connect-focus-out "focus-out-event"
  (_fun _GtkWidget _pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o on-focus #f))) #f))
(define-signal-handler connect-delete "delete-event"
  (_fun _GtkWidget _pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o notify 'close))) #t))
(define-signal-handler connect-window-state "window-state-event"
  (_fun _GtkWidget _GdkEventWindowState-pointer -> _gboolean)
  (lambda (w e) (let ([o (owner-of w)]) (when o (send o on-window-state e))) #f))
(define-signal-handler connect-size-allocate "size-allocate"
  (_fun _GtkWidget _pointer -> _void)
  (lambda (w a) (let ([o (owner-of w)]) (when o (send o on-allocate)))))
(define-signal-handler connect-scale-notify "notify::scale-factor"
  (_fun _GtkWidget _pointer -> _void)
  (lambda (w p) (let ([o (owner-of w)]) (when o (send o on-scale-change)))))
(define-signal-handler connect-draw "draw"
  (_fun _GtkWidget _pointer -> _gboolean)
  (lambda (w cr) (let ([o (owner-of w)]) (when o (send o on-draw cr))) #t))
(define-signal-handler connect-drag-data-received "drag-data-received"
  (_fun _GtkWidget _pointer _int _int _pointer _uint _uint -> _void)
  (lambda (w ctx x y data info time)
    (let ([o (owner-of w)]) (when o (send o on-drop x y data)))))
;; input method signals (the IM context is the "widget")
(define-signal-handler connect-commit "commit"
  (_fun _GtkWidget _string/utf-8 -> _void)
  (lambda (im s) (let ([o (owner-of im)]) (when o (send o on-im-commit s)))))
(define-signal-handler connect-preedit-changed "preedit-changed"
  (_fun _GtkWidget -> _void)
  (lambda (im) (let ([o (owner-of im)]) (when o (send o on-preedit-changed)))))

;; "file:///a%20b\r\nfile:///c\r\n" -> paths (only file: URIs)
(define (uri-list->paths bstr)
  (for/list ([m (regexp-match* #rx#"file://[^/\r\n]*(/[^\r\n]*)" bstr #:match-select cadr)])
    (string->path (uri-decode (bytes->string/utf-8 m #\?)))))

;; ------------------------------------------------------------
;; cursors

(define standard-cursors (make-hasheq))
(define image-cursors (make-weak-hasheq))
(define (cursor-name sym)
  (case sym
    [(ibeam) "text"]
    [(hand) "pointer"]
    [(cross bullseye) "crosshair"]
    [(watch) "wait"]
    [(size-n/s) "ns-resize"]
    [(size-e/w) "ew-resize"]
    [(size-ne/sw) "nesw-resize"]
    [(size-nw/se) "nwse-resize"]
    [(blank) "none"]
    [else "default"]))
(define (cursor-for c)
  (cond
    [(vector? c)
     (define bm (vector-ref c 0))
     (or (hash-ref image-cursors bm #f)
         (let ([cur (gdk_cursor_new_from_pixbuf (gdk_display_get_default)
                                                (bitmap->pixbuf bm)
                                                (inexact->exact (round (vector-ref c 1)))
                                                (inexact->exact (round (vector-ref c 2))))])
           (hash-set! image-cursors bm cur)
           cur))]
    [else
     (or (hash-ref standard-cursors c #f)
         (let ([cur (or (gdk_cursor_new_from_name (gdk_display_get_default) (cursor-name c))
                        (gdk_cursor_new_from_name (gdk_display_get_default) "default"))])
           (hash-set! standard-cursors c cur)
           cur))]))

;; ------------------------------------------------------------
;; the window

(define gtk-window%
  (class* object% (host-window<%>)
    (init-field handler host
                [title ""] [x #f] [y #f] [w 100] [h 100]
                [dialog? #f] [style null])
    (super-new)

    (define/public (get-handler) handler)
    (define owner #f)
    (define/public (set-owner! o) (set! owner o))
    (define/public (get-owner) owner)

    (define cw (max 1 w))     ; client size, points
    (define ch (max 1 h))
    (define pos-x (or x 0))
    (define pos-y (or y 0))
    (define shown? #f)
    (define active? #f)
    (define win-state 0)
    (define cursor 'arrow)

    (define win (gtk_window_new GTK_WINDOW_TOPLEVEL))
    (define area (gtk_drawing_area_new))
    (define im (gtk_im_multicontext_new))
    (for ([p (list win area im)]) (hash-set! owners (ptr-key p) this))
    (gtk_window_set_title win (or title ""))
    (when dialog? (gtk_window_set_type_hint win GDK_WINDOW_TYPE_HINT_DIALOG))
    (when (memq 'no-caption style) (gtk_window_set_decorated win #f))
    (when (or (memq 'no-resize-border style)
              (and dialog? (not (memq 'resize-border style))))
      (gtk_window_set_resizable win #f))
    (when (memq 'float style) (gtk_window_set_keep_above win #t))
    (when no-activate?
      (gtk_window_set_accept_focus win #f)
      (gtk_window_set_focus_on_map win #f))
    (gtk_container_add win area)
    (gtk_widget_set_can_focus area #t)
    (gtk_widget_add_events area (bitwise-ior GDK_BUTTON_PRESS_MASK GDK_BUTTON_RELEASE_MASK
                                             GDK_POINTER_MOTION_MASK
                                             GDK_ENTER_NOTIFY_MASK GDK_LEAVE_NOTIFY_MASK
                                             GDK_SCROLL_MASK GDK_SMOOTH_SCROLL_MASK
                                             GDK_KEY_PRESS_MASK GDK_KEY_RELEASE_MASK
                                             GDK_FOCUS_CHANGE_MASK GDK_STRUCTURE_MASK))
    (gtk_window_set_default_size win (px w) (px h))
    (when (or x y) (gtk_window_move win (px pos-x) (px pos-y)))
    (connect-button-press area)
    (connect-button-release area)
    (connect-motion area)
    (connect-leave area)
    (connect-scroll area)
    (connect-draw area)
    (connect-size-allocate area)
    (connect-scale-notify area)
    (connect-drag-data-received area)
    (connect-key-press win)
    (connect-key-release win)
    (connect-focus-in win)
    (connect-focus-out win)
    (connect-delete win)
    (connect-window-state win)
    (connect-commit im)
    (connect-preedit-changed im)
    (gtk_im_context_set_use_preedit im #t)
    (gtk_drag_dest_set area 7 2) ; GTK_DEST_DEFAULT_ALL, GDK_ACTION_COPY
    (gtk_drag_dest_add_uri_targets area)
    (gtk_widget_realize area)
    (gtk_im_context_set_client_window im (gtk_widget_get_window area))

    (define/private (px v) (max 1 (inexact->exact (round (->px v)))))

    (define/public (notify kind)
      (handler (hev kind 0 0)))
    ;; input events (dropped while the window fades out)
    (define/private (input e) (unless ignore-input? (handler e)))

    ;; ---------------- tests
    (define frame #f)         ; the last presented bitmap
    (define frame-count 0)
    (define/public (get-frame) frame)
    (define/public (get-frame-count) frame-count)
    (define/public (get-cursor) cursor)
    (define/public (get-gtk-window) win)
    (define/public (get-gtk-area) area)
    (define/public (get-im-context) im)

    ;; ---------------- host-window<%>
    (define/public (show on?)
      ;; may be called in atomic mode
      (unless (eq? shown? (and on? #t))
        (set! shown? (and on? #t))
        (cond
          [on?
           (send host note-window this #t)
           (gtk_window_resize win (px cw) (px ch))
           (gtk_widget_show_all win)
           (unless no-activate? (gtk_window_present win))
           (gtk_widget_grab_focus area)
           (apply-cursor)
           (notify 'expose)]
          [else
           (send host note-window this #f)
           (gtk_widget_hide win)
           (when active?
             (set! active? #f)
             (gtk_im_context_focus_out im)
             (notify 'deactivate))])))
    (define/public (is-shown?) shown?)
    (define/public (set-title s) (gtk_window_set_title win s))
    (define/public (get-title) (or (gtk_window_get_title win) ""))

    ;; The new size is reported at once (racket/gui lays out right after asking) and
    ;; confirmed or corrected by the allocation GTK makes (`on-allocate`).
    (define/public (set-client-size nw nh)
      (define nw* (max min-w 1 nw))
      (define nh* (max min-h 1 nh))
      (unless (and (= nw* cw) (= nh* ch))
        (set! cw nw*) (set! ch nh*)
        (atomically (gtk_window_resize win (px nw*) (px nh*)))
        (notify 'resize)))
    (define/public (get-client-size) (values cw ch))
    (define/public (set-position nx ny)
      (unless (and (= nx pos-x) (= ny pos-y))
        (set! pos-x nx) (set! pos-y ny)
        ;; no effect on Wayland, where clients do not place their windows
        (atomically (gtk_window_move win (inexact->exact (round (->px nx)))
                                     (inexact->exact (round (->px ny)))))
        (notify 'move)))
    (define/public (get-position)
      (cond
        [(and shown? (not wayland?))
         (define-values (gx gy) (atomically (gtk_window_get_position win)))
         (values (->pt gx) (->pt gy))]
        [else (values pos-x pos-y)]))

    ;; the frame is a CPU bitmap made by the surface (no GPU window surfaces on Linux yet)
    (define/public (make-frame-bitmap pw ph s) #f)

    ;; opacity (dialog fades; honored where the compositor supports toplevel opacity, i.e.
    ;; X11 with a compositing manager, not Wayland) and input ignored while fading out
    (define alpha 1.0)
    (define alpha-log null) ; newest first, for tests
    (define/public (set-alpha a)
      (set! alpha a)
      (set! alpha-log (cons a alpha-log))
      (atomically (gtk_widget_set_opacity win a)))
    (define/public (get-alpha) alpha)
    (define/public (get-alpha-log) (reverse alpha-log))
    (define/public (clear-alpha-log!) (set! alpha-log null))
    (define ignore-input? #f)
    ;; A dialog that starts fading out gives the keyboard back at once (as the headless
    ;; host does): the next shown window is presented and takes the focus now rather than
    ;; when the compositor sees this one unmapped at the end of the fade.
    (define/public (set-ignore-input on?)
      (set! ignore-input? (and on? #t))
      (when (and on? active?)
        (atomically
         (synthesize-focus #f)
         (send host activate-next this))))
    (define/public (ignores-input?) ignore-input?)

    (define/public (get-backing-scale)
      (* ui-scale (atomically (gtk_widget_get_scale_factor area))))

    ;; ---------------- presentation
    ;; The dirty rows of the frame are copied into `front`, a libcairo image surface of
    ;; this window (the frame bitmap keeps being drawn into by the render thread; GTK
    ;; paints later, from its frame clock), and GTK is asked to repaint those areas.
    (define front #f)
    (define front-w 0) (define front-h 0)
    (define front-scale 1.0) ; frame pixels per logical pixel
    (define/public (present bm [rects #f])
      (define sc (send bm get-backing-scale))
      (define pw (inexact->exact (ceiling (* sc (send bm get-width)))))
      (define ph (inexact->exact (ceiling (* sc (send bm get-height)))))
      (define cs (send bm get-cairo-surface))
      (sel:cairo_surface_flush cs)
      (define src (sel:cairo_image_surface_get_data* cs))
      (define src-stride (sel:cairo_image_surface_get_stride cs))
      (define all? (not (and rects front (= front-w pw) (= front-h ph))))
      (define dev-rects
        (if all?
            (list (vector 0 0 pw ph))
            (for/list ([r (in-list rects)])
              (vector (max 0 (inexact->exact (floor (* sc (vector-ref r 0)))))
                      (max 0 (inexact->exact (floor (* sc (vector-ref r 1)))))
                      (min pw (inexact->exact (ceiling (* sc (vector-ref r 2)))))
                      (min ph (inexact->exact (ceiling (* sc (vector-ref r 3)))))))))
      (start-atomic)
      (unless (and front (= front-w pw) (= front-h ph))
        (when front (cairo_surface_destroy front))
        (set! front (cairo_image_surface_create CAIRO_FORMAT_ARGB32 pw ph))
        (set! front-w pw) (set! front-h ph))
      (set! front-scale (/ sc ui-scale))
      (cairo_surface_flush front)
      (define dst (cairo_image_surface_get_data front))
      (define dst-stride (cairo_image_surface_get_stride front))
      (when src
        (for ([r (in-list dev-rects)])
          (define l (vector-ref r 0)) (define t (vector-ref r 1))
          (define n (* 4 (- (vector-ref r 2) l)))
          (when (positive? n)
            (for ([row (in-range t (vector-ref r 3))])
              (memcpy dst (+ (* row dst-stride) (* 4 l)) src (+ (* row src-stride) (* 4 l)) n)))))
      (cairo_surface_mark_dirty front)
      (cond
        [all? (gtk_widget_queue_draw area)]
        [else
         (for ([r (in-list dev-rects)])
           (define l (inexact->exact (floor (/ (vector-ref r 0) front-scale))))
           (define t (inexact->exact (floor (/ (vector-ref r 1) front-scale))))
           (define rr (inexact->exact (ceiling (/ (vector-ref r 2) front-scale))))
           (define b (inexact->exact (ceiling (/ (vector-ref r 3) front-scale))))
           (when (and (< l rr) (< t b))
             (gtk_widget_queue_draw_area area l t (- rr l) (- b t))))])
      (set! frame bm)
      (set! frame-count (add1 frame-count))
      (end-atomic)
      (unless src
        ;; a bitmap without pixel access (should not happen): copy through ARGB
        (present-argb bm pw ph)))

    (define/private (present-argb bm pw ph)
      (define b (make-bytes (* 4 pw ph)))
      (send bm get-argb-pixels 0 0 pw ph b #f #t #:unscaled? #t)
      (atomically
       (define dst (cairo_image_surface_get_data front))
       (define stride (cairo_image_surface_get_stride front))
       (for* ([y (in-range ph)] [x (in-range pw)])
         (define i (* 4 (+ x (* y pw))))
         (define o (+ (* y stride) (* 4 x)))
         (ptr-set! dst _uint8 'abs o (bytes-ref b (+ i 3)))
         (ptr-set! dst _uint8 'abs (+ o 1) (bytes-ref b (+ i 2)))
         (ptr-set! dst _uint8 'abs (+ o 2) (bytes-ref b (+ i 1)))
         (ptr-set! dst _uint8 'abs (+ o 3) (bytes-ref b i)))
       (cairo_surface_mark_dirty front)
       (gtk_widget_queue_draw area)))

    ;; "draw" (atomic): GTK has clipped `cr` to the invalid region
    (define draw-count 0)
    (define/public (get-draw-count) draw-count)
    (define/public (on-draw cr)
      (when front
        (set! draw-count (add1 draw-count))
        (cairo_surface_set_device_scale front front-scale front-scale)
        (cairo_set_source_surface cr front 0.0 0.0)
        (cairo_paint cr)))

    ;; for tests: (list a r g b) of the presented buffer at device pixel x, y
    (define/public (presented-argb-at x y)
      (and front
           (atomically
            (cairo_surface_flush front)
            (define p (cairo_image_surface_get_data front))
            (define o (+ (* y (cairo_image_surface_get_stride front)) (* 4 x)))
            (define (b i) (ptr-ref p _uint8 'abs (+ o i)))
            (list (b 3) (b 2) (b 1) (b 0)))))

    (define/public (activate)
      (unless no-activate?
        (atomically (gtk_window_present win))))
    (define/public (is-active?) active?)

    (define min-w 1) (define min-h 1)
    (define max-w #f) (define max-h #f)
    (define/public (set-min-size mw mh)
      (set! min-w (max 1 mw)) (set! min-h (max 1 mh))
      (apply-hints))
    (define/public (set-max-size mw mh)
      (set! max-w mw) (set! max-h mh)
      (apply-hints))
    (define/private (apply-hints)
      (define g (make-GdkGeometry (px min-w) (px min-h)
                                  (if max-w (px max-w) 32000) (if max-h (px max-h) 32000)
                                  0 0 0 0 0.0 0.0 0))
      (atomically
       (gtk_window_set_geometry_hints win #f g (bitwise-ior GDK_HINT_MIN_SIZE
                                                            (if (or max-w max-h) GDK_HINT_MAX_SIZE 0)))))

    (define/public (set-cursor c)
      (set! cursor c)
      (atomically (apply-cursor)))
    (define/private (apply-cursor)
      (define gw (gtk_widget_get_window area))
      (when gw (gdk_window_set_cursor gw (cursor-for cursor))))

    (define/public (set-modified on?) (void))
    (define/public (minimize on?)
      (atomically (if on? (gtk_window_iconify win) (gtk_window_deiconify win))))
    (define/public (maximize on?)
      (atomically (if on? (gtk_window_maximize win) (gtk_window_unmaximize win))))
    (define/public (is-minimized?) (positive? (bitwise-and win-state GDK_WINDOW_STATE_ICONIFIED)))
    ;; a minimized window shows nothing: the surface neither renders nor presents it (it keeps
    ;; what is dirty), and the window is exposed again when it is restored
    (define render-skipped? #f)
    (define/public (showing-content?) (not (is-minimized?)))
    (define/public (render-skipped!) (set! render-skipped? #t))
    (define/public (is-maximized?) (positive? (bitwise-and win-state GDK_WINDOW_STATE_MAXIMIZED)))
    (define/public (fullscreen on?)
      (atomically (if on? (gtk_window_fullscreen win) (gtk_window_unfullscreen win))))
    (define/public (is-fullscreen?) (positive? (bitwise-and win-state GDK_WINDOW_STATE_FULLSCREEN)))
    (define/public (destroy) (show #f))

    ;; the caret of the focused text (window points): where the IM's candidate window goes
    (define text-caret #f)
    (define/public (set-text-caret x y w h)
      (set! text-caret (list x y w h))
      (atomically
       (gtk_im_context_set_cursor_location
        im (make-GdkRectangle (inexact->exact (round (->px x))) (inexact->exact (round (->px y)))
                              (max 1 (inexact->exact (round (->px w))))
                              (max 1 (inexact->exact (round (->px h))))))))
    (define/public (get-text-caret) text-caret)

    ;; ---------------- GTK signals (atomic mode)
    (define/public (on-allocate)
      (define nw (->pt (gtk_widget_get_allocated_width area)))
      (define nh (->pt (gtk_widget_get_allocated_height area)))
      (unless (and (= nw cw) (= nh ch))
        (set! cw (max 1 nw)) (set! ch (max 1 nh))
        (notify 'resize)))
    (define/public (on-scale-change) (notify 'scale))
    (define/public (on-window-state e)
      (set! win-state (GdkEventWindowState-new_window_state e))
      (when (and render-skipped? (not (is-minimized?)))
        (set! render-skipped? #f)
        (notify 'expose))
      (unless (zero? (bitwise-and (GdkEventWindowState-changed_mask e)
                                  (bitwise-ior GDK_WINDOW_STATE_MAXIMIZED GDK_WINDOW_STATE_FULLSCREEN)))
        (notify 'move)))
    (define/public (on-focus in?)
      (unless (eq? in? active?)
        (set! active? in?)
        (cond
          [in? (gtk_im_context_focus_in im) (notify 'activate)]
          [else (gtk_im_context_focus_out im) (notify 'deactivate)])))

    (define/public (on-button e press?)
      (define type (GdkEventButton-type e))
      (define b (button-sym (GdkEventButton-button e)))
      ;; GDK_2BUTTON_PRESS / 3BUTTON_PRESS follow the ordinary presses: skipped (as wx/gtk)
      (when (and b (or (not press?) (= type GDK_BUTTON_PRESS)))
        (define state (GdkEventButton-state e))
        (input (hev (if press? 'mouse-down 'mouse-up)
                      (->pt (GdkEventButton-x e)) (->pt (GdkEventButton-y e))
                      #:button b
                      #:buttons (let ([l (remq b (buttons-of state))]) (if press? (cons b l) l))
                      #:mods (mods-of state)
                      #:time (GdkEventButton-time e)))))
    (define/public (on-motion e)
      (define state (GdkEventMotion-state e))
      (input (hev 'mouse-move (->pt (GdkEventMotion-x e)) (->pt (GdkEventMotion-y e))
                    #:buttons (buttons-of state) #:mods (mods-of state)
                    #:time (GdkEventMotion-time e))))
    (define/public (on-leave e)
      (when (= (GdkEventCrossing-mode e) GDK_CROSSING_NORMAL)
        (input (hev 'mouse-leave (->pt (GdkEventCrossing-x e)) (->pt (GdkEventCrossing-y e))
                      #:mods (mods-of (GdkEventCrossing-state e))
                      #:time (GdkEventCrossing-time e)))))
    (define/public (on-scroll ep)
      (define e (cast ep _pointer _GdkEventScroll-pointer))
      (define dir (GdkEventScroll-direction e))
      ;; hevent: dy > 0 = wheel up (content moves down), dx > 0 = wheel left
      (define-values (dx dy)
        (cond
          [(= dir GDK_SCROLL_UP) (values 0 1)]
          [(= dir GDK_SCROLL_DOWN) (values 0 -1)]
          [(= dir GDK_SCROLL_LEFT) (values 1 0)]
          [(= dir GDK_SCROLL_RIGHT) (values -1 0)]
          [else (let-values ([(sx sy) (gdk_event_get_scroll_deltas ep)])
                  (values (- sx) (- sy)))]))
      (unless (and (zero? dx) (zero? dy))
        (define state (GdkEventScroll-state e))
        (input (hev 'wheel (->pt (GdkEventScroll-x e)) (->pt (GdkEventScroll-y e))
                      #:buttons (buttons-of state) #:mods (mods-of state)
                      #:dx dx #:dy dy #:time (GdkEventScroll-time e)))))

    ;; Keys go through the input method first (GtkIMContext: IBus, the Wayland text-input
    ;; protocol, or GTK's own compose/dead-key/Ctrl-Shift-U handling). What it commits
    ;; arrives through `on-im-commit`: one character for the key being filtered becomes a
    ;; key-down with that character (so keymaps see ordinary keys), anything else a 'text
    ;; event; its composition in progress becomes 'marked events. Keys it does not take
    ;; are ordinary key events, as on the gtk platform (map-key-code, other-shift codes).
    (define filtering #f)       ; the GdkEventKey being filtered
    (define marked? #f)         ; a composition is shown
    (define/public (on-key e press?)
      (set! filtering e)
      (define taken? (gtk_im_context_filter_keypress im e))
      (set! filtering #f)
      (unless taken?
        (key-event e press?))
      #t)
    (define/private (key-event e press? [code #f])
      (define kv (GdkEventKey-keyval e))
      (define k (or code (keyval->code kv)))
      (when k
        (define-values (s ag sag cl) (get-alts e))
        (define other (and s (let ([c (keyval->code s)]) (and (not (equal? c k)) c))))
        (input (hev (if press? 'key-down 'key-up) #f #f
                      #:mods (mods-of (GdkEventKey-state e))
                      #:key k #:other other
                      #:time (GdkEventKey-time e)))))
    (define/public (on-im-commit s)
      (define e filtering)
      (define was-marked? marked?)
      (when marked? (set-marked "" 0))
      (cond
        [(and e (not was-marked?)
              (= 1 (string-length s))
              (= (GdkEventKey-type e) GDK_KEY_PRESS))
         (key-event e #t (string-ref s 0))]
        [(positive? (string-length s))
         (input (hev 'text #f #f #:text s #:time (if e (GdkEventKey-time e) (current-milliseconds))))]
        [else (void)]))
    (define/public (on-preedit-changed)
      (define-values (sp attrs pos) (gtk_im_context_get_preedit_string im))
      (define s (if sp (cast sp _pointer _string/utf-8) ""))
      (when sp (g_free sp))
      (when attrs (pango_attr_list_unref attrs))
      (unless (and (not marked?) (equal? s ""))
        (set-marked s pos)))
    (define/private (set-marked s pos)
      (set! marked? (positive? (string-length s)))
      (input (hevent 'marked pos 0 #f null null #f #f s 0 0 0 (current-milliseconds))))
    (define/public (get-marked?) marked?)

    (define/public (on-drop x y data)
      (define n (gtk_selection_data_get_length data))
      (when (positive? n)
        (define b (make-bytes n))
        (memcpy b (gtk_selection_data_get_data data) n)
        (for ([p (in-list (uri-list->paths b))])
          (input (hev 'drop-file (->pt x) (->pt y) #:text (path->string p))))))

    ;; ---------------- input injection (tests): through GTK's own event dispatch
    ;; An hevent for mouse, wheel, key and close is turned into the GdkEvent a compositor
    ;; would send and given to gtk_main_do_event, so it takes the same path (signals, the
    ;; input method, translation) as real input. Other kinds go to the handler directly.
    ;; A session without a keyboard (sway headless) never gives a window the keyboard focus,
    ;; so input injected into a window that does not have it first gives it the focus, as
    ;; a user's click or the compositor would ('activate / 'deactivate do only that).
    (define/public (inject ev)
      (case (hevent-kind ev)
        [(mouse-down mouse-up mouse-move wheel key-down key-up close)
         (atomically
          (unless (or active? no-activate?) (synthesize-focus #t))
          (synthesize ev))]
        [(activate deactivate) (atomically (synthesize-focus (eq? (hevent-kind ev) 'activate)))]
        [else (handler ev)]))

    (define/private (synthesize-focus in?)
      (when in? (send host deactivate-others this))
      (define gev (gdk_event_new GDK_FOCUS_CHANGE))
      (ptr-set! gev _pointer 1 (g_object_ref (gtk_widget_get_window win)))
      (ptr-set! gev _int8 (* 2 (ctype-sizeof _pointer)) 1)
      (set-GdkEventFocus-in! (cast gev _pointer _GdkEventFocus-pointer) (if in? 1 0))
      (define kb (gdk_seat_get_keyboard (gdk_display_get_default_seat (gdk_display_get_default))))
      (when kb (gdk_event_set_device gev kb))
      (gtk_main_do_event gev)
      (gdk_event_free gev))

    (define/private (synthesize ev)
      (define kind (hevent-kind ev))
      (define gw (if (eq? kind 'close) (gtk_widget_get_window win) (gtk_widget_get_window area)))
      (define seat (gdk_display_get_default_seat (gdk_display_get_default)))
      (define state (state-of (hevent-mods ev) (hevent-buttons ev)))
      (define t (bitwise-and (current-milliseconds) #xFFFFFFFF))
      (define (x) (exact->inexact (->px (or (hevent-x ev) 0))))
      (define (y) (exact->inexact (->px (or (hevent-y ev) 0))))
      (define gev
        (case kind
          [(close) (gdk_event_new GDK_DELETE)]
          [(mouse-down mouse-up)
           (define ge (gdk_event_new (if (eq? kind 'mouse-down) GDK_BUTTON_PRESS GDK_BUTTON_RELEASE)))
           (define b (cast ge _pointer _GdkEventButton-pointer))
           (set-GdkEventButton-time! b t)
           (set-GdkEventButton-x! b (x)) (set-GdkEventButton-y! b (y))
           (set-GdkEventButton-state! b (bitwise-ior
                                         state
                                         (if (eq? kind 'mouse-up) (button-mask (hevent-button ev)) 0)))
           (set-GdkEventButton-button! b (case (hevent-button ev) [(right) 3] [(middle) 2] [else 1]))
           ge]
          [(mouse-move)
           (define ge (gdk_event_new GDK_MOTION_NOTIFY))
           (define m (cast ge _pointer _GdkEventMotion-pointer))
           (set-GdkEventMotion-time! m t)
           (set-GdkEventMotion-x! m (x)) (set-GdkEventMotion-y! m (y))
           (set-GdkEventMotion-state! m state)
           ge]
          [(wheel)
           (define ge (gdk_event_new GDK_SCROLL))
           (define s (cast ge _pointer _GdkEventScroll-pointer))
           (set-GdkEventScroll-time! s t)
           (set-GdkEventScroll-x! s (x)) (set-GdkEventScroll-y! s (y))
           (set-GdkEventScroll-state! s state)
           (define dy (hevent-dy ev))
           (define dx (hevent-dx ev))
           (set-GdkEventScroll-direction! s (cond [(positive? dy) GDK_SCROLL_UP]
                                                  [(negative? dy) GDK_SCROLL_DOWN]
                                                  [(positive? dx) GDK_SCROLL_LEFT]
                                                  [else GDK_SCROLL_RIGHT]))
           ge]
          [(key-down key-up)
           (define ge (gdk_event_new (if (eq? kind 'key-down) GDK_KEY_PRESS GDK_KEY_RELEASE)))
           (define k (cast ge _pointer _GdkEventKey-pointer))
           (define kv (code->keyval (hevent-key ev)))
           (set-GdkEventKey-time! k t)
           (set-GdkEventKey-state! k state)
           (set-GdkEventKey-keyval! k kv)
           (set-GdkEventKey-hardware_keycode! k (keyval->hardware kv))
           ge]))
      (ptr-set! gev _pointer 1 (g_object_ref gw)) ; any.window (freed with the event)
      (ptr-set! gev _int8 (* 2 (ctype-sizeof _pointer)) 1) ; any.send_event
      (define dev (if (memq kind '(key-down key-up)) (gdk_seat_get_keyboard seat) (gdk_seat_get_pointer seat)))
      (when dev (gdk_event_set_device gev dev))
      (gtk_main_do_event gev)
      (gdk_event_free gev))))

(define (button-mask b)
  (case b [(right) GDK_BUTTON3_MASK] [(middle) GDK_BUTTON2_MASK] [else GDK_BUTTON1_MASK]))
(define (state-of mods buttons)
  (bitwise-ior (if (memq 'shift mods) GDK_SHIFT_MASK 0)
               (if (memq 'control mods) GDK_CONTROL_MASK 0)
               (if (memq 'meta mods) GDK_MOD1_MASK 0)
               (if (memq 'alt mods) GDK_META_MASK 0)
               (if (memq 'caps mods) GDK_LOCK_MASK 0)
               (for/fold ([m 0]) ([b (in-list (or buttons null))]) (bitwise-ior m (button-mask b)))))

;; racket key code -> GDK keyval (inverse of map-key-code, else the character's keyval)
(define special-keyvals
  (for*/fold ([h (hash)]) ([kv (in-range #xff00 #x10000)]
                           [c (in-value (map-key-code kv))]
                           #:when (and c (not (hash-ref h c #f))))
    (hash-set h c kv)))
(define (code->keyval c)
  (cond
    [(exact-integer? c) c] ; a GDK keyval itself (tests: dead keys)
    [(hash-ref special-keyvals c #f)
     => (lambda (kv) kv)]
    [(eqv? c #\u7F) #xffff]
    [(char? c) (gdk_unicode_to_keyval (char->integer c))]
    [else 0]))
(define (keyval->hardware kv)
  (define-values (keys n) (gdk_keymap_get_entries_for_keyval (gdk_keymap_get_default) kv))
  (cond
    [(and keys (positive? n))
     (begin0 (GdkKeymapKey-keycode (ptr-ref keys _GdkKeymapKey 0))
             (g_free keys))]
    [else 0]))

;; ------------------------------------------------------------
;; clipboard: GTK's asynchronous requests, answered while the event pump runs

(define (clipboard) (gtk_clipboard_get (gdk_atom_intern "CLIPBOARD" #f)))

(define pending (make-hash)) ; id -> (cons semaphore box)
(define next-id 0)
(define (text-received cb str data)
  (define p (hash-ref pending (cast data _pointer _intptr) #f))
  (when p
    (set-box! (cdr p) (and str (cast str _pointer _string/utf-8)))
    (semaphore-post (car p))))
(define (image-received cb pixbuf data)
  (define p (hash-ref pending (cast data _pointer _intptr) #f))
  (when p
    (set-box! (cdr p)
              (and pixbuf
                   (let ([r (gdk_pixbuf_save_to_buffer pixbuf "png")])
                     (and r
                          (let ([b (make-bytes (cdr r))])
                            (memcpy b (car r) (cdr r))
                            (g_free (car r))
                            b)))))
    (semaphore-post (car p))))
(define text_received (function-ptr text-received (_fun #:atomic? #t _pointer _pointer _pointer -> _void)))
(define image_received (function-ptr image-received (_fun #:atomic? #t _pointer _pointer _pointer -> _void)))
(define-gtk gtk_clipboard_request_text (_fun _GtkClipboard _fpointer _intptr -> _void))
(define-gtk gtk_clipboard_request_image (_fun _GtkClipboard _fpointer _intptr -> _void))

(define (request! start)
  (define s (make-semaphore))
  (define b (box #f))
  (define id (atomically (set! next-id (add1 next-id)) next-id))
  (hash-set! pending id (cons s b))
  (atomically (start id))
  (sync/timeout 2.0 s)
  (hash-remove! pending id)
  (unbox b))

;; ------------------------------------------------------------

(define host%
  (class* object% (host<%>)
    (super-new)
    (define windows null) ; shown, most recently shown first
    (define started? #f)
    (define/public (start!)
      (unless started?
        (set! started? #t)
        (gtk-start-event-pump)))
    (define/public (make-window handler
                                #:title [title ""]
                                #:x [x #f] #:y [y #f] #:w [w 100] #:h [h 100]
                                #:dialog? [dialog? #f]
                                #:parent [parent #f]
                                #:style [style null]
                                #:eventspace [get-es #f])
      (atomically
       (new gtk-window% [handler handler] [host this] [title (or title "")]
            [x x] [y y] [w w] [h h] [dialog? dialog?] [style style])))
    (define/public (note-window win on?)
      (set! windows (let ([l (remq win windows)]) (if on? (cons win l) l))))
    (define/public (get-windows) windows)
    (define/public (activate-next w)
      (for/first ([o (in-list windows)] #:unless (eq? o w))
        (send o activate)
        (send o inject (hevent 'activate 0 0 #f null null #f #f #f 0 0 1 0))))
    ;; synthesized focus (tests): one window has it at a time
    (define/public (deactivate-others w)
      (for ([o (in-list windows)] #:unless (eq? o w))
        (when (send o is-active?) (send o inject (hevent 'deactivate 0 0 #f null null #f #f #f 0 0 1 0)))))

    (define/private (monitor)
      (define d (gdk_display_get_default))
      (or (gdk_display_get_primary_monitor d) (gdk_display_get_monitor d 0)))
    (define/private (monitor-rect all?)
      (define r (make-GdkRectangle 0 0 1024 768))
      (define m (monitor))
      (when m ((if all? gdk_monitor_get_geometry gdk_monitor_get_workarea) m r))
      r)
    (define/public (screen-size all?)
      (define r (atomically (monitor-rect all?)))
      (values (->pt (GdkRectangle-width r)) (->pt (GdkRectangle-height r))))
    (define/public (screen-origin all?)
      (define r (atomically (monitor-rect all?)))
      (values (->pt (GdkRectangle-x r)) (->pt (GdkRectangle-y r))))
    (define/public (screen-count)
      (atomically (gdk_display_get_n_monitors (gdk_display_get_default))))
    (define/public (backing-scale)
      (* ui-scale (atomically (let ([m (monitor)]) (if m (gdk_monitor_get_scale_factor m) 1)))))

    (define/public (clipboard-text)
      (request! (lambda (id) (gtk_clipboard_request_text (clipboard) text_received id))))
    (define/public (set-clipboard-text! s)
      (atomically (gtk_clipboard_set_text (clipboard) s -1)))
    (define/public (clipboard-bitmap)
      (define png (request! (lambda (id) (gtk_clipboard_request_image (clipboard) image_received id))))
      (and png
           (with-handlers ([exn:fail? (lambda (e) #f)])
             (read-bitmap (open-input-bytes png) 'png/alpha))))
    (define/public (set-clipboard-bitmap! bm)
      (define pb (bitmap->pixbuf bm))
      (atomically (gtk_clipboard_set_image (clipboard) pb)))

    (define/public (bell) (atomically (gdk_display_beep (gdk_display_get_default))))
    (define/public (has-hover?) #t)
    (define/public (mouse-position)
      ;; on Wayland only known relative to the window under the pointer
      (define-values (x y)
        (atomically
         (define ptr (gdk_seat_get_pointer (gdk_display_get_default_seat (gdk_display_get_default))))
         (if ptr (gdk_device_get_position ptr #f) (values 0 0))))
      (values (->pt x) (->pt y) null null))
    (define/public (dark-mode?)
      (or (equal? (getenv "PLT_SKIA_DARK") "1")
          (let ([t (getenv "GTK_THEME")]) (and t (regexp-match? #rx"(?i:dark)" t)))))
    ;; GTK's "enable animations" setting (off in GNOME's Reduce Animation / accessibility)
    (define/public (reduce-motion?)
      (not (atomically (g_object_get_bool (gtk_settings_get_default) "gtk-enable-animations"))))
    (define/public (single-surface?) #f)
    (define keyboard? #f)
    (define/public (show-keyboard on?) (set! keyboard? (and on? #t)))
    (define/public (keyboard-shown?) keyboard?)
    (define/public (wake!) (g_main_context_wakeup #f))))
