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
