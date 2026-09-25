#lang racket/base
;; Picks the host implementation (see host.rkt) once per process.
(require racket/class
         racket/runtime-path
         (for-syntax racket/base))

(provide (protect-out the-host
                      host-kind))

(define-runtime-module-path-index headless-lib "host-headless.rkt")
(define-runtime-module-path-index cocoa-lib "host-cocoa.rkt")
(define-runtime-module-path-index ios-lib "host-ios.rkt")
(define-runtime-module-path-index gtk-lib "host-gtk.rkt")
(define-runtime-module-path-index android-lib "host-android.rkt")

(define host-kind
  (let ([env (getenv "PLT_SKIA_HOST")])
    (cond
      [(and env (member env '("headless" "cocoa" "ios" "gtk" "android"))) (string->symbol env)]
      [(eq? (system-type 'os*) 'ios) 'ios]
      ;; Android reports 'linux; every Android process has ANDROID_ROOT
      [(getenv "ANDROID_ROOT") 'android]
      [(eq? (system-type) 'macosx) 'cocoa]
      ;; Linux etc.: GTK when there is a display (Wayland or X11)
      [(and (eq? (system-type) 'unix) (or (getenv "WAYLAND_DISPLAY") (getenv "DISPLAY"))) 'gtk]
      [else 'headless])))

(define the-host
  (new (dynamic-require (case host-kind
                          [(cocoa) cocoa-lib]
                          [(ios) ios-lib]
                          [(android) android-lib]
                          [(gtk) gtk-lib]
                          [else headless-lib])
                        'host%)))
