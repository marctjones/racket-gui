#lang racket/base
;; Method names used only inside the skia platform. They are local member
;; names so they cannot collide with the methods that the mred layer
;; (mred/private/*.rkt, wxme, framework, applications) defines on subclasses
;; of the wx classes.
(require racket/class)

(provide (protect-out (all-defined-out)))

(define-local-member-name
  ;; views
  get-view get-content-view get-surface
  client-origin-in-root get-client-screen-origin
  get-canvas-backing-scale
  ;; input protocol (surface.rkt -> wx objects and scrollers)
  deliver-mouse deliver-key handle-mouse handle-key
  skipping-enter-leave?
  get-effective-cursor get-default-cursor
  ;; focus
  has-keyboard-focus? set-focus-wx get-focus-wx child-hidden
  ;; frames
  get-host-window on-host-resize on-host-move on-host-close on-host-activate
  frame-active? menu-bar-changed
  ;; items
  draw-control redraw is-hover? is-pressed? set-hover! set-pressed! inside-control?
  show-focus? get-control-font set-control-font
  get-children
  begin-busy end-busy begin-backing-draw end-backing-draw
  wants-soft-keyboard?)
