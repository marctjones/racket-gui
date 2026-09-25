#lang racket/base
;; For gtk-host-test.rkt: the skia platform on its GTK host when there is a display
;; (Wayland or X11) on Linux/Unix; otherwise the test does nothing. GTK's own input method
;; (compose, dead keys, Ctrl-Shift-U) unless GTK_IM_MODULE is set, so that composition is
;; testable without an IM daemon.
(when (and (eq? (system-type) 'unix)
           (or (getenv "WAYLAND_DISPLAY") (getenv "DISPLAY")))
  (void (putenv "PLT_SKIA_TEST_HOST" "gtk"))
  (unless (getenv "GTK_IM_MODULE")
    (void (putenv "GTK_IM_MODULE" "gtk-im-context-simple"))))
