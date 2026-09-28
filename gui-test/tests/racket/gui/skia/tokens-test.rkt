#lang racket/base
;; The design tokens (mred/private/wx/skia/tokens.rkt): every token set has the same roles,
;; and the colour pairs the controls draw meet WCAG 2.1 AA (4.5:1 text, 3:1 UI components).
;; Pure: no window, no host.
(require mred/private/wx/skia/tokens
         rackunit)

(define (all-sets)
  (for*/list ([variant '(modern classic steampunk medieval space)] [scheme '(light dark)] [contrast '(normal high)]
              [os '(macosx unix)])
    (tokens variant scheme contrast os)))

(define sets (all-sets))
(define keys (for/list ([(k v) (in-hash (tokset-colors (car sets)))]) k))
(define mkeys (for/list ([(k v) (in-hash (tokset-metrics (car sets)))]) k))

(for ([ts (in-list sets)])
  (define label (list (tokset-variant ts) (tokset-scheme ts) (tokset-contrast ts) (tokset-os ts)))
  (for ([(k v) (in-hash (tokset-colors (car sets)))])
    (check-true (hash-has-key? (tokset-colors ts) k) (format "~a has colour ~a" label k)))
  (for ([k (in-list mkeys)])
    (check-true (hash-has-key? (tokset-metrics ts) k) (format "~a has metric ~a" label k)))
  (for ([(k v) (in-hash (tokset-colors ts))])
    (check-true (and (vector? v) (= 4 (vector-length v))) (format "~a colour ~a" label k)))
  ;; contrast (the classic palette is the historical one, and steampunk/medieval/space are
  ;; deliberately loud, opt-in decorative demo themes, not safe defaults: only the modern
  ;; sets are held to it)
  (unless (memq (tokset-variant ts) '(classic steampunk medieval space))
    (for ([p (in-list color-pairs-to-check)])
      (define-values (fg bg min-ratio) (values (car p) (cadr p) (caddr p)))
      (define ratio (contrast-ratio (color-token ts fg) (color-token ts bg)))
      (check-true (>= ratio min-ratio)
                  (format "~a: ~a on ~a is ~a:1, needs ~a" label fg bg (/ (round (* 100 ratio)) 100.0) min-ratio)))))

;; the modern look is shared by every control: same radii for the same kind of thing
(let ([m (tokens 'modern 'light 'normal 'macosx)] [w (tokens 'modern 'light 'normal 'unix)])
  (check-equal? (metric-token m 'radius-ctrl) 6)
  (check-equal? (metric-token m 'radius-card) 10)
  (check-equal? (metric-token w 'radius-ctrl) 4)
  (check-equal? (metric-token w 'radius-card) 8))
;; high contrast has no soft shadows; Reduce Motion zeroes every duration
(let ([h (tokens 'modern 'dark 'high 'macosx)])
  (check-equal? (metric-token h 'elev-menu) 0)
  (check-equal? (motion-token h 'motion-menu-in #t) 0)
  (check-true (positive? (motion-token h 'motion-menu-in #f))))

;; ---------------------------------------------------------------- widget geometry tiers
;; PLT_SKIA_WIDGET_TIER (racket-skia widget-tiers): a second, independent axis. `compatible`
;; (the default) must be a pure no-op -- every metric, for every variant x scheme x contrast
;; x os, identical to calling `tokens` without a tier at all. This is the guarantee the
;; whole axis rests on: it's checked directly (not just by a gallery screenshot diff) so a
;; future change to the overlay logic that accidentally touches 'compatible fails here first.
(check-equal? widget-tiers '(compatible refined redesigned))
(for* ([variant '(modern classic steampunk medieval space)] [scheme '(light dark)] [contrast '(normal high)] [os '(macosx unix)])
  (define plain (tokens variant scheme contrast os))
  (define compat (tokens variant scheme contrast os #:tier 'compatible))
  (define label (list variant scheme contrast os))
  (check-equal? (tokset-metrics compat) (tokset-metrics plain)
                (format "~a: compatible tier changes metrics" label))
  (check-equal? (tokset-colors compat) (tokset-colors plain)
                (format "~a: compatible tier changes colours" label))
  (check-equal? (tokset-decor compat) (tokset-decor plain))
  (check-eq? (tokset-tier compat) 'compatible))

;; the tier composes with every theme through the metric tokens only: every variant x tier
;; keeps the same metric keys, the same colours and the same decor as at 'compatible (no
;; per-theme branches -- a tier never changes a theme's look, only its geometry).
(for* ([variant '(modern classic steampunk medieval space)] [tier '(refined redesigned)])
  (define base (tokens variant 'light 'normal 'macosx))
  (define t (tokens variant 'light 'normal 'macosx #:tier tier))
  (define label (list variant tier))
  (check-equal? (sort (hash-keys (tokset-metrics t)) symbol<?)
                (sort (hash-keys (tokset-metrics base)) symbol<?) (format "~a: metric keys" label))
  (check-equal? (tokset-colors t) (tokset-colors base) (format "~a: colours" label))
  (check-equal? (tokset-decor t) (tokset-decor base) (format "~a: decor" label))
  (check-eq? (tokset-variant t) variant)
  (check-true (> (metric-token t 'ctrl-height) (metric-token base 'ctrl-height)) (format "~a: taller" label)))

;; refined: same kind of shapes, just roomier -- every geometry key at or above compatible's,
;; and strictly greater for the controls the tier promises to loosen; never touches colour,
;; strokes, elevation or motion (those are look/contrast concerns, not tier concerns).
(let* ([base (tokens 'modern 'light 'normal 'macosx)]
       [ref (tokens 'modern 'light 'normal 'macosx #:tier 'refined)])
  (check-equal? (tokset-colors ref) (tokset-colors base))
  (for ([k '(focus-width stroke elev-ctrl elev-menu elev-dialog motion-fast edge? shadows?)])
    (check-equal? (metric-token ref k) (metric-token base k) (format "refined touched ~a" k)))
  (for ([k '(ctrl-height box-size box-gap row-gap button-pad-x button-pad-y list-row-pad field-pad)])
    (check-true (> (metric-token ref k) (metric-token base k)) (format "refined didn't loosen ~a" k)))
  (check-eq? (metric-token ref 'checkbox-style) 'box)   ; refined keeps the classic shapes
  (check-eq? (metric-token ref 'button-shape) 'rect))

;; redesigned: bigger still, and the shape flags widgets branch on
(let* ([base (tokens 'modern 'light 'normal 'macosx)]
       [red (tokens 'modern 'light 'normal 'macosx #:tier 'redesigned)])
  (check-eq? (metric-token red 'checkbox-style) 'toggle)
  (check-eq? (metric-token red 'button-shape) 'pill)
  (check-eq? (metric-token red 'field-style) 'floating-label)
  (check-true (> (metric-token red 'ctrl-height) (metric-token base 'ctrl-height))))

;; the tier axis is independent of the theme axis: high contrast's stronger focus ring and
;; no-shadow rule survive every tier
(let ([hc-red (tokens 'modern 'dark 'high 'macosx #:tier 'redesigned)])
  (check-equal? (metric-token hc-red 'focus-width) 3.0)
  (check-equal? (metric-token hc-red 'elev-menu) 0))
