#lang racket/base
;; The host interface: the only OS-facing part of the skia platform.
;;
;; A host provides top-level windows (a rectangle of pixels plus input), the
;; event-loop integration, the clipboard, cursors and screen metrics. Everything
;; inside a window is drawn by Racket (see surface.rkt). Implementations:
;;   host-cocoa.rkt     macOS (NSApplication / NSWindow via ffi/unsafe/objc)
;;   host-ios.rkt       iOS (the UIKit shim in racket-mobile/ios-app/RacketHost.m)
;;   host-headless.rkt  no OS at all: windows render to bitmaps, tests inject input
;; A Linux host (Wayland/X11) is added by writing one more host-*.rkt that
;; implements `host<%>` and `host-window<%>`.
;;
;; Selection happens in the-host.rkt: PLT_SKIA_HOST=headless|cocoa|ios, else by OS.
(require racket/class)

(provide (protect-out host<%>
                      host-window<%>
                      (struct-out hevent)))

;; An input event from a host window. Coordinates are in window points
;; (client area, y down). `mods` is a list of 'shift 'control 'meta 'alt 'caps.
;; kind: 'mouse-down 'mouse-up 'mouse-move 'mouse-leave 'wheel
;;       'key-down 'key-up 'text
;;       'resize 'move 'close 'activate 'deactivate 'expose 'scale
;; button: 'left 'middle 'right (for mouse-down/up), buttons: list of held buttons
;; key: a racket key-code (char or symbol) for key-down/up
;; other-key: key code ignoring modifiers (for shortcuts), or #f
;; text: string for 'text (IME / composed input), else #f
;; dx, dy: wheel deltas in lines (positive dy = content moves down = wheel up)
;; clicks: click count for mouse-down
(struct hevent (kind x y button buttons mods key other-key text dx dy clicks time)
  #:transparent)

(define host<%>
  (interface ()
    start!                ; install event-loop integration (called once)
    make-window           ; (make-window handler #:title #:x #:y #:w #:h #:dialog? #:parent #:style) -> host-window<%>
    screen-size           ; (all?) -> (values w h)   usable area unless all?
    screen-origin         ; (all?) -> (values x y)
    screen-count
    backing-scale         ; -> real (main screen)
    clipboard-text        ; -> string or #f
    set-clipboard-text!   ; string -> void
    clipboard-bitmap      ; -> bitmap% or #f
    set-clipboard-bitmap! ; bitmap% -> void
    bell
    has-hover?            ; pointer has a hover state (mouse), #f for touch
    mouse-position        ; -> (values x y buttons mods) in screen coords
    dark-mode?
    single-surface?       ; #t when top-level windows share one screen (iOS)
    show-keyboard         ; on? -> void (soft keyboard; no-op on desktop)
    wake!))               ; wake the event loop from another OS thread

(define host-window<%>
  (interface ()
    show                  ; on? -> void
    is-shown?
    set-title             ; string -> void
    set-client-size       ; w h -> void (points)
    get-client-size       ; -> (values w h)
    set-position          ; x y -> void (client top-left, screen points)
    get-position          ; -> (values x y)
    get-backing-scale     ; -> real
    present               ; bitmap% [rects] -> void (whole client area, bitmap is at backing scale;
                          ;   rects: list of #(l t r b) in points that changed since the last present, or #f)
    activate              ; bring to front and take keyboard focus
    is-active?
    set-min-size          ; w h -> void
    set-max-size          ; w h -> void (#f = unbounded)
    set-cursor            ; symbol -> void ('arrow 'ibeam 'hand 'cross 'watch 'size-e/w ...)
    set-modified          ; on? -> void
    minimize              ; on? -> void
    maximize              ; on? -> void
    is-minimized?
    is-maximized?
    fullscreen            ; on? -> void
    is-fullscreen?
    destroy))

