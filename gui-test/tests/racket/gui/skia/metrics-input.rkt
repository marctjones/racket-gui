#lang racket/base
;; The input injection of metrics-scenarios.rkt for the OS it runs on: NSEvents on macOS
;; (metrics-input-cocoa.rkt), GdkEvents on Linux (metrics-input-gtk.rkt; for the native gtk
;; backend and the skia platform's GTK host alike). Loaded after racket/gui, so that the
;; OS toolkit is initialized.
(require racket/runtime-path
         (for-syntax racket/base))
(provide ns-window mouse-event key-event send-event! post-event! type-key! PAGE-DOWN)

(define-runtime-module-path-index cocoa-impl "metrics-input-cocoa.rkt")
(define-runtime-module-path-index gtk-impl "metrics-input-gtk.rkt")
(define impl (if (eq? (system-type) 'macosx) cocoa-impl gtk-impl))

(define-syntax-rule (from-impl name ...)
  (begin (define name (dynamic-require impl 'name)) ...))
(from-impl ns-window mouse-event key-event send-event! post-event! type-key! PAGE-DOWN)
