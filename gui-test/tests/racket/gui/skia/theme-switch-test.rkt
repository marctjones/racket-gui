#lang racket/base
;; Manual verification for live theme switching (racket-gui `set-current-skia-theme!`,
;; exposed through racket-studio-tools' "Studio > Theme" menu as `studio-set-theme!`).
;;
;; Uses a plain frame with a self-drawn skia control (a check-box%, which theme.rkt draws
;; via draw-ctrl-surface/focus-ring etc., using the live token set) rather than a DrRacket
;; window: DrRacket's own chrome (native menu bar, framework text editor) mostly isn't
;; drawn through wx/skia/theme.rkt at all, so a DrRacket screenshot diff can't actually
;; prove the live-switch mechanism works or doesn't -- a directly-drawn control can.
;; (Separately, `studio-current-theme`/`studio-theme-variants` below ARE exercised through
;; racket-studio-tools' real theme-bridge.rkt, confirming that half of the wiring.)
(require racket/file
         "harness.rkt"
         racket/class
         racket/gui/base
         rackunit)

(define shots-dir (getenv "PLT_STUDIO_WIDGET_SHOTS"))
(when shots-dir (make-directory* shots-dir))

;; the same two bindings racket-studio-tools/theme-bridge.rkt dynamic-requires for its
;; "Studio > Theme" menu -- gone through the bridge itself, so this also proves that path.
(define theme-bridge-mod (collection-file-path "theme-bridge.rkt" "racket-studio-tools"))
(define studio-set-theme! (dynamic-require theme-bridge-mod 'studio-set-theme!))
(define studio-current-theme (dynamic-require theme-bridge-mod 'studio-current-theme))
(define studio-theme-variants (dynamic-require theme-bridge-mod 'studio-theme-variants))

(printf "theme variants available: ~a\n" (studio-theme-variants))
(printf "current theme at start: ~a\n" (studio-current-theme))

(define f (new frame% [label "live theme test"] [width 240] [height 160]))
(define p (new vertical-panel% [parent f] [border 20]))
(new check-box% [parent p] [label "A check box"] [value #t])
(new button% [parent p] [label "A button"])
(send f show #t)
(for ([i (in-range 10)]) (sleep 0.1) (pump-events 1))

(define w (car (skia-windows)))
(check-true (and w #t) "the test window is shown")

(when shots-dir (skia-save-png w (build-path shots-dir "live-theme-widget-before.png")))
(define bm-before (skia-snapshot w))

;; stability check: two more snapshots, nothing touched, should already match -- if this
;; ever fails, the diff below isn't trustworthy either.
(for ([i (in-range 5)]) (sleep 0.1) (pump-events 1))
(define bm-quiescent (skia-snapshot w))
(check-true (not (region-changed? bm-before bm-quiescent 0 0 (send bm-before get-width) (send bm-before get-height)))
            "window is stable before any theme switch")

;; flip to the other variant (simulating a "Studio > Theme" menu click)
(define start (studio-current-theme))
(define other (or (for/first ([v (in-list (studio-theme-variants))] #:unless (eq? v start)) v) start))
(printf "switching ~a -> ~a\n" start other)
(studio-set-theme! other)
(for ([i (in-range 10)]) (sleep 0.1) (pump-events 1))
(check-equal? (studio-current-theme) other "theme actually switched")

(when shots-dir (skia-save-png w (build-path shots-dir "live-theme-widget-after.png")))
(define bm-after (skia-snapshot w))
(define changed? (region-changed? bm-before bm-after 0 0 (send bm-before get-width) (send bm-before get-height)))
(printf "widget pixels changed after switch: ~a\n" changed?)
(check-true changed? "switching the theme actually changed the drawn control's rendered pixels")

;; switch back
(studio-set-theme! start)
(for ([i (in-range 10)]) (sleep 0.1) (pump-events 1))
(check-equal? (studio-current-theme) start "theme switched back")

(when shots-dir (skia-save-png w (build-path shots-dir "live-theme-widget-restored.png")))
(define bm-restored (skia-snapshot w))
(define restored? (not (region-changed? bm-before bm-restored 0 0 (send bm-before get-width) (send bm-before get-height))))
(printf "widget pixels restored: ~a\n" restored?)
(check-true restored? "switching back restores the original rendering")

(skia-close w)
(pump-events)
(printf "ALL OK\n")
(exit 0)
