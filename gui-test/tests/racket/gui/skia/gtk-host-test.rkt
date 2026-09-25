#lang racket/base
;; The GTK host (host-gtk.rkt) with real windows: runs on Linux when a Wayland or X11
;; display is available (e.g. a headless sway session), otherwise does nothing.
;; Input is injected as GdkEvents dispatched by GTK (the path of real input: signals,
;; GtkIMContext, key translation); pixels are checked in the window's presented buffer
;; (what the draw handler paints), and, under sway, on screen with grim.
(require "gtk-env.rkt"
         "harness.rkt"
         racket/class
         racket/gui/base
         racket/list
         racket/port
         racket/system
         json
         (only-in mred/private/wx/skia/host hevent)
         rackunit)

(define gtk? (eq? (skia-host-kind) 'gtk))
(unless gtk? (printf "gtk-host-test: no display or not Linux; skipped\n"))

(when gtk?
  (define uri-list->paths (dynamic-require 'mred/private/wx/skia/host-gtk 'uri-list->paths))
  (define events null)
  (define (note! e) (set! events (cons e events)))
  (define color (make-color 70 130 180))
  (define f (new (class frame%
                   (super-new)
                   (define/augment (on-close) (note! '(close))))
                 [label "GTK Host"] [width 360] [height 260]))
  (define c (new (class canvas%
                   (super-new)
                   (define/override (on-event e)
                     (note! (list 'mouse (send e get-event-type) (send e get-x) (send e get-y)
                                  (send e get-shift-down))))
                   (define/override (on-char e)
                     (note! (list 'key (send e get-key-code) (send e get-control-down) (send e get-meta-down)))))
                 [parent f] [min-height 120]
                 [paint-callback (lambda (c dc)
                                   (send dc set-brush color 'solid)
                                   (send dc set-pen color 1 'solid)
                                   (send dc draw-rectangle 0 0 100 60))]))
  (define tf (new text-field% [parent f] [label "Text"]))
  (send f show #t)
  (define w (find-skia-window "GTK Host"))
  (check-true (and w #t) "a GTK window")
  (define surface (send w get-owner))
  (define (wait-until pred [secs 3.0])
    (define deadline (+ (current-inexact-milliseconds) (* 1000 secs)))
    (let loop ()
      (pump-events)
      (or (pred) (and (< (current-inexact-milliseconds) deadline) (sleep 0.02) (loop)))))

  ;; ---------------- presentation
  (define-values (cx cy) (client->window c 0 0))
  (define sc (send w get-backing-scale))
  (define (presented x y) ; (list r g b) of the presented buffer at window point x, y
    (define p (send w presented-argb-at (inexact->exact (floor (* sc x))) (inexact->exact (floor (* sc y)))))
    (and p (cdr p)))
  (check-true (wait-until (lambda () (positive? (send w get-draw-count))))
              "GTK painted the window (draw signal)")
  (check-true (color-near? (presented (+ cx 20) (+ cy 20)) 70 130 180)
              (format "presented buffer shows the canvas: ~a" (presented (+ cx 20) (+ cy 20))))
  (check-color w (+ cx 20) (+ cy 20) 70 130 180)
  (check-equal? (presented (+ cx 200) (+ cy 20)) (skia-pixel w (+ cx 200) (+ cy 20))
                "presented buffer = the frame")
  ;; a partial update reaches the presented buffer (dirty rows only)
  (set! color (make-color 200 40 40))
  (send c refresh)
  (check-true (wait-until (lambda () (color-near? (presented (+ cx 20) (+ cy 20)) 200 40 40)))
              "a canvas repaint is presented")
  (define region (skia-last-render-region w))
  (check-true (pair? region) (format "the repaint was partial: ~a" region))

  ;; on screen, through the compositor (sway: window position from the tree, grim)
  (define (sway-content-origin title)
    (define tree (with-handlers ([exn:fail? (lambda (e) #f)])
                   (string->jsexpr (with-output-to-string (lambda () (system "swaymsg -t get_tree"))))))
    (let find ([n tree])
      (cond
        [(not (hash? n)) #f]
        [(equal? (hash-ref n 'name #f) title)
         (define r (hash-ref n 'rect)) (define wr (hash-ref n 'window_rect))
         (cons (+ (hash-ref r 'x) (hash-ref wr 'x)) (+ (hash-ref r 'y) (hash-ref wr 'y)))]
        [else (for/or ([k (append (hash-ref n 'nodes null) (hash-ref n 'floating_nodes null))]) (find k))])))
  (define (screen-pixel sx sy)
    (define png (with-output-to-bytes (lambda () (system (format "grim -g '~a,~a 1x1' -" sx sy)))))
    (and (positive? (bytes-length png))
         (let ([bm (read-bitmap (open-input-bytes png))] [px (make-bytes 4)])
           (send bm get-argb-pixels 0 0 1 1 px)
           (list (bytes-ref px 1) (bytes-ref px 2) (bytes-ref px 3)))))
  (when (and (getenv "SWAYSOCK") (find-executable-path "grim"))
    (define o (sway-content-origin "GTK Host"))
    (check-true (and o #t) "sway knows the window")
    (when o
      (check-true (wait-until (lambda () (color-near? (screen-pixel (+ (car o) cx 20) (+ (cdr o) cy 20)) 200 40 40)))
                  (format "the compositor shows the frame: ~a" (screen-pixel (+ (car o) cx 20) (+ (cdr o) cy 20))))))

  ;; ---------------- input through GDK events
  (set! events null)
  (skia-mouse w 'mouse-move (+ cx 30) (+ cy 20))
  (skia-mouse w 'mouse-down (+ cx 31) (+ cy 21) #:mods '(shift))
  (skia-mouse w 'mouse-up (+ cx 31) (+ cy 21))
  (check-not-false (member '(mouse motion 30 20 #f) events))
  (check-not-false (member '(mouse left-down 31 21 #t) events))
  (check-not-false (member '(mouse left-up 31 21 #f) events))
  (check-true (send c has-focus?) "a click focuses the canvas")
  (set! events null)
  (skia-key w #\a)
  (skia-key w #\c #:mods '(control))
  (skia-key w 'left #:mods '(meta))
  (check-equal? (filter (lambda (e) (not (eq? (cadr e) 'release))) (reverse events))
                '((key #\a #f #f) (key #\c #t #f) (key left #f #t)))
  (set! events null)
  (skia-wheel w (+ cx 10) (+ cy 10) 1.0)
  (skia-wheel w (+ cx 10) (+ cy 10) -1.0)
  (check-equal? (map cadr (reverse events)) '(wheel-up wheel-down))

  ;; ---------------- typing and input methods (GtkIMContextSimple)
  (define-values (tx ty) (client->window tf (- (send tf get-width) 20) 10))
  (skia-click w tx ty)
  (skia-type w "héllo")
  (check-equal? (send tf get-value) "héllo" "typed text goes through the input method")
  (send tf set-value "")
  ;; a dead key: acute accent, then e
  (skia-key w #xfe51) ; dead_acute
  (define marked-after-dead (send surface get-marked-text))
  (skia-key w #\e)
  (check-equal? (send tf get-value) "é" "dead key + e commits é")
  (check-equal? (send surface get-marked-text) "" "no marked text after the commit")
  ;; Ctrl-Shift-U: hexadecimal entry shown as marked text until Space commits
  (send tf set-value "")
  (skia-key w #\U #:mods '(control shift))
  ;; GTK takes the digits once Control and Shift were released
  (send w inject (hevent 'key-up #f #f #f null '(control shift) 'shift #f #f 0 0 1 0))
  (send w inject (hevent 'key-up #f #f #f null '(control) 'control #f #f 0 0 1 0))
  (skia-type w "3bb")
  (check-true (regexp-match? #rx"3bb" (send surface get-marked-text))
              (format "the hex sequence is marked text: ~s (dead key: ~s)"
                      (send surface get-marked-text) marked-after-dead))
  (check-equal? (send tf get-value) "" "the editor is unchanged while composing")
  (skia-key w #\space)
  (check-equal? (send tf get-value) "λ" "Space commits U+03BB")
  (check-equal? (send surface get-marked-text) "")
  (check-true (skia-full-render-matches? w) "no leftover marked text")

  ;; ---------------- real input through the compositor (sway's seat cursor, wtype's virtual
  ;; keyboard): Wayland events, not synthesized GdkEvents
  (define sway? (and (getenv "SWAYSOCK") (getenv "WAYLAND_DISPLAY") (find-executable-path "swaymsg")))
  (define origin (and sway? (sway-content-origin "GTK Host")))
  (when origin
    (define (sway-cmd fmt . args) (system (string-append "swaymsg -q " (apply format fmt args))))
    ;; a pointer click through the compositor, when the seat has a pointer (a headless
    ;; sway session without input devices has none)
    (define seat-caps
      (with-handlers ([exn:fail? (lambda (e) 0)])
        (hash-ref (car (string->jsexpr (with-output-to-string (lambda () (system "swaymsg -t get_seats")))))
                  'capabilities 0)))
    (when (odd? seat-caps)
      (set! events null)
      (sway-cmd "'seat - cursor set ~a ~a'" (+ (car origin) cx 25) (+ (cdr origin) cy 15))
      (sway-cmd "'seat - cursor press button1'")
      (sway-cmd "'seat - cursor release button1'")
      (check-true (wait-until (lambda () (member '(mouse left-up 25 15 #f) events)))
                  (format "a click through the compositor reaches the canvas: ~s" (reverse events))))
    (when (find-executable-path "wtype")
      (send tf set-value "")
      (send tf focus)
      (sway-cmd "'[title=\"GTK Host\"] focus'")
      (pump-events)
      ;; wtype's virtual keyboard: -s 300 waits for the compositor to give it the focus
      ;; (without it, the first key is lost with native GTK windows too)
      ;; (in a UTF-8 locale: wtype decodes its argument with the locale's encoding)
      (system* (find-executable-path "env") "LC_ALL=C.UTF-8"
               (find-executable-path "wtype") "-s" "300" (string->bytes/utf-8 "wayland é"))
      (check-true (wait-until (lambda () (equal? (send tf get-value) "wayland é")))
                  (format "typing through the compositor (wtype): ~s" (send tf get-value)))))

  ;; ---------------- clipboard (GTK clipboard, and other processes through wl-clipboard)
  (send the-clipboard set-clipboard-string "from racket" 0)
  (check-equal? (send the-clipboard get-clipboard-string 0) "from racket")
  (when (and origin (find-executable-path "wtype") (find-executable-path "wl-paste"))
    (check-equal? (with-output-to-string (lambda () (system "wl-paste -n"))) "from racket"
                  "another process reads our clipboard")
    ;; wl-copy stays in the background serving the selection: detach it from our ports
    (system "printf 'from outside' | wl-copy >/dev/null 2>&1")
    (check-true (wait-until (lambda () (equal? (send the-clipboard get-clipboard-string 0) "from outside")))
                "we read another process's clipboard"))
  (define img (make-bitmap 8 6))
  (let ([dc (send img make-dc)])
    (send dc set-brush (make-color 10 200 30) 'solid) (send dc set-pen "black" 0 'transparent)
    (send dc draw-rectangle 0 0 8 6))
  (send the-clipboard set-clipboard-bitmap img 0)
  (define back (send the-clipboard get-clipboard-bitmap 0))
  (check-true (and back (= 8 (send back get-width)) (= 6 (send back get-height))) "a bitmap round trip")
  (when back
    (define px (make-bytes 4))
    (send back get-argb-pixels 3 3 1 1 px)
    (check-equal? (cdr (bytes->list px)) '(10 200 30)))

  ;; ---------------- resize: GTK allocates the new size, frame and presented buffer follow
  (skia-resize w 420 300)
  (check-true (wait-until (lambda ()
                            (define-values (ww hh) (send w get-client-size))
                            (and (= ww 420) (= hh 300)
                                 (let ([bm (send w get-frame)]) (and bm (= 420 (send bm get-width))))
                                 (and (send w presented-argb-at (inexact->exact (floor (* sc 419)))
                                                                (inexact->exact (floor (* sc 299))))
                                      #t))))
              "resized: client size, frame and presented buffer")
  (check-equal? (send f get-width) 420)

  ;; ---------------- cursors, file drops, close box
  (send c set-cursor (make-object cursor% 'ibeam))
  (skia-mouse w 'mouse-move (+ cx 40) (+ cy 20))
  (check-equal? (send w get-cursor) 'ibeam)
  (check-equal? (uri-list->paths #"file:///tmp/a%20b.txt\r\nhttp://x/y\r\nfile://host/etc/c\r\n")
                (list (string->path "/tmp/a b.txt") (string->path "/etc/c")))
  (define dropped #f)
  (send c accept-drop-files #t)
  (define c-drop (new (class canvas% (super-new) (define/override (on-drop-file p) (set! dropped p)))
                      [parent f]))
  (send c-drop accept-drop-files #t)
  (pump-events)
  (define-values (dx dy) (client->window c-drop 5 5))
  (send w inject (hevent 'drop-file dx dy #f null null #f #f "/tmp/x.rkt" 0 0 1 0))
  (pump-events)
  (check-equal? dropped (string->path "/tmp/x.rkt"))
  (set! events null)
  (skia-close w)
  (check-not-false (member '(close) events) "the close box (a GDK delete event) closes the frame")
  (check-false (send f is-shown?))
  (void (system "pkill -x wl-copy >/dev/null 2>&1")))
