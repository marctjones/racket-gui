#lang racket/base
;; The look of the self-drawn controls. Colours, radii, sizes, elevation, focus-ring
;; geometry and motion come from the design tokens (tokens.rkt); this module picks the
;; token set for the environment (PLT_SKIA_THEME, the host's appearance) and provides the
;; drawing helpers over racket/draw's dc<%>, so every pixel goes through racket/draw
;; (Cairo today, Skia with the draw shim).
;;
;;   PLT_SKIA_THEME=system      (default) modern look, light or dark as the host reports
;;   PLT_SKIA_THEME=light|dark  modern look, forced scheme
;;   PLT_SKIA_THEME=classic     the look before the tokens (Fluent, radius 4, no shadows)
;;   PLT_SKIA_THEME=high-contrast   modern high-contrast palette (also: the host's setting,
;;                              or PLT_SKIA_HIGH_CONTRAST=1)
;;   PLT_SKIA_THEME=steampunk  a deliberately loud brass/copper/leather demo theme: riveted
;;                              control plates and a glowing-copper accent, proving the
;;                              token architecture stretches past palette tweaks
;;   PLT_SKIA_THEME=medieval    OPT-IN decorative theme: stone/wood/parchment, carved borders
;;   PLT_SKIA_THEME=space       OPT-IN decorative theme: sci-fi HUD, glowing thin borders
;;                              (steampunk/medieval/space are not safe defaults -- see tokens.rkt)
;;
;; A second, independent selector picks the widget GEOMETRY tier (racket-skia widget-tiers):
;;   PLT_SKIA_WIDGET_TIER=compatible  (default) today's exact metrics; a pure rename of the
;;                              tokens that already shipped -- zero behaviour change.
;;   PLT_SKIA_WIDGET_TIER=refined     modest loosening: more padding, slightly taller
;;                              controls, more room between grouped controls.
;;   PLT_SKIA_WIDGET_TIER=redesigned  full geometric freedom (toggle-switch check boxes,
;;                              pill default buttons, a floating-label text-field look).
;; It composes freely with PLT_SKIA_THEME: any colour theme x any tier is valid. See
;; tokens.rkt's header and SKIA.md ("Widget geometry tiers") for the compatibility guarantees.
(require racket/class
         racket/draw
         "tokens.rkt"
         "the-host.rkt")

(provide (protect-out T
                      M
                      dark-theme?
                      classic-theme?
                      widget-tier
                      refined-tier?
                      redesigned-tier?
                      steampunk-theme?
                      refresh-theme!
                      poll-theme!
                      theme-generation
                      theme-description
                      set-current-skia-theme!
                      current-skia-theme
                      set-theme-repaint-hook!
                      motion-ms
                      type-font
                      control-font
                      control-font-bold
                      small-control-font
                      control-font-face
                      control-font-size
                      text-size
                      reset-dc!
                      fill-rrect
                      stroke-rrect
                      fill-rect
                      draw-line
                      draw-text-in
                      draw-text-centered
                      focus-ring
                      focus-ring-inside
                      draw-shadow
                      draw-ctrl-surface
                      draw-glow
                      draw-accent-glow
                      draw-check-mark
                      draw-chevron
                      draw-label
                      label-size
                      strip-mnemonic
                      call-with-clip
                      mix))

(define (host-flag method)
  (with-handlers ([void (lambda (e) #f)])
    (and (object-method-arity-includes? the-host method 0)
         (dynamic-send the-host method))))

;; PLT_SKIA_WIDGET_TIER: independent of PLT_SKIA_THEME. Unknown/unset -> 'compatible, so
;; the default is always the pure-rename tier.
(define (compute-tier)
  (case (let ([s (getenv "PLT_SKIA_WIDGET_TIER")]) (and s (string-downcase s)))
    [("refined") 'refined]
    [("redesigned") 'redesigned]
    [else 'compatible]))

;; Live theme-variant override (e.g. the racket-studio-tools "Studio > Theme" menu):
;; a box holding a symbol from `token-variants`, or #f to follow PLT_SKIA_THEME (the
;; env var stays the default so nothing changes for anyone not using the switcher).
;; `set-current-skia-theme!` is the only public way to change it; it lives here (not
;; as a plain top-level box) so every caller goes through the repaint trigger below.
(define variant-override (box #f))

;; the token set for the environment now
(define (compute-tokset)
  (define v (let ([s (getenv "PLT_SKIA_THEME")]) (and s (string-downcase s))))
  ;; env-variant: the PLT_SKIA_THEME string mapped to a token-variants symbol; the live
  ;; override (set-current-skia-theme!, e.g. from the racket-studio-tools "Studio > Theme"
  ;; menu) takes precedence when set. Every predicate below derives from `variant` (never
  ;; straight from `v`), so a live switch to a decorative theme is indistinguishable from
  ;; launching with that PLT_SKIA_THEME value set.
  (define env-variant (cond [(equal? v "classic") 'classic]
                             [(equal? v "steampunk") 'steampunk]
                             [(equal? v "medieval") 'medieval]   ; opt-in decorative (tokens.rkt)
                             [(equal? v "space") 'space]         ; opt-in decorative (tokens.rkt)
                             [else 'modern]))
  (define variant (or (unbox variant-override) env-variant))
  (define classic? (eq? variant 'classic))
  (define steampunk? (eq? variant 'steampunk))
  (define scheme
    (cond [steampunk? 'dark]      ; one dramatic dark-leather look, not a light/dark pair
          [(equal? v "dark") 'dark]
          [(equal? v "light") 'light]
          [(host-flag 'dark-mode?) 'dark]
          [else 'light]))
  (define contrast
    (if (or (equal? v "high-contrast")
            (equal? (getenv "PLT_SKIA_HIGH_CONTRAST") "1")
            (host-flag 'high-contrast?))
        'high
        'normal))
  (tokens variant scheme contrast (system-type) #:tier (compute-tier)))

;; Repaint trigger reused by `set-current-skia-theme!`: surface.rkt installs the real
;; hook (repaint every live surface), the same action the OS-appearance watcher thread
;; already takes when `poll-theme!` detects a change. Defaults to a no-op so theme.rkt
;; stays loadable stand-alone (e.g. from tests) before any surface exists.
(define repaint-hook (box void))
(define (set-theme-repaint-hook! thunk) (set-box! repaint-hook thunk))
(define (repaint-all-for-theme!) ((unbox repaint-hook)))

;; Set (or clear, with #f) the live theme-variant override and repaint every open
;; window if the effective token set actually changed. `variant` should be one of
;; `token-variants` (tokens.rkt); an unrecognised symbol is accepted here too (tokens.rkt
;; is the module that validates/handles it) so this module never needs updating when a
;; new theme variant is added.
(define (set-current-skia-theme! variant)
  (set-box! variant-override variant)
  (when (refresh-theme!) (repaint-all-for-theme!))
  (void))
(define (current-skia-theme) (tokset-variant ts))

(define (->color v)
  (make-object color% (inexact->exact (round (vector-ref v 0))) (inexact->exact (round (vector-ref v 1)))
    (inexact->exact (round (vector-ref v 2))) (vector-ref v 3)))

(define (colors-of ts)
  (for/hasheq ([(k v) (in-hash (tokset-colors ts))]) (values k (->color v))))

(define ts (compute-tokset))
(define colors (colors-of ts))
(define generation 0)
;; the theme follows the host's appearance; refresh-theme! re-reads it (returns #t when the
;; token set changed); poll-theme! does so at most once a second (the surface calls it
;; when it renders, so that a change of the system's light/dark or contrast setting shows).
(define (refresh-theme!)
  (define n (compute-tokset))
  (cond
    [(equal? n ts) #f]
    [else (set! ts n) (set! colors (colors-of n)) (set! generation (add1 generation)) #t]))
(define last-poll 0)
(define (poll-theme!)
  (define now (current-inexact-milliseconds))
  (and (> (- now last-poll) 1000)
       (begin (set! last-poll now) (refresh-theme!))))
(define (theme-generation) generation)
(define (theme-description)
  (list (tokset-variant ts) (tokset-scheme ts) (tokset-contrast ts)))

(define (T k) (hash-ref colors k))
(define (M k) (metric-token ts k))
(define (dark-theme?) (eq? (tokset-scheme ts) 'dark))
(define (classic-theme?) (eq? (tokset-variant ts) 'classic))
(define (widget-tier) (tokset-tier ts))
(define (refined-tier?) (eq? (widget-tier) 'refined))
(define (redesigned-tier?) (eq? (widget-tier) 'redesigned))
(define (steampunk-theme?) (eq? (tokset-variant ts) 'steampunk))
;; the three opt-in decorative themes (tokens.rkt): each draws control surfaces and focus
;; differently, not just with different colours -- see draw-ctrl-surface below.
(define (medieval-theme?) (eq? (tokset-variant ts) 'medieval))
(define (space-theme?) (eq? (tokset-variant ts) 'space))

;; motion durations in ms, 0 with Reduce Motion (or PLT_SKIA_ANIMATIONS=0)
(define (motion-ms key)
  (define v (getenv "PLT_SKIA_ANIMATIONS"))
  (cond [(equal? v "0") 0]
        [(equal? v "1") (metric-token ts key)]
        [else (motion-token ts key (and (host-flag 'reduce-motion?) #t))]))

(define (mix c1 c2 t)
  (define (m a b) (inexact->exact (round (+ (* a (- 1 t)) (* b t)))))
  (make-object color%
    (m (send c1 red) (send c2 red))
    (m (send c1 green) (send c2 green))
    (m (send c1 blue) (send c2 blue))
    (+ (* (send c1 alpha) (- 1 t)) (* (send c2 alpha) t))))

;; the same colour at a different alpha (used to stack the "space" theme's glow outlines)
(define (with-alpha c a)
  (make-object color% (send c red) (send c green) (send c blue) a))

;; ------------------------------------------------------------ fonts

;; steampunk wants a serif/slab label face for its ornate look; medieval a serif
;; ("castle/tavern"); space a monospace ("technical HUD"). No such font is bundled with
;; racket-gui -- racket-skia/fonts only bundles Inter (Regular/Medium/SemiBold/Bold), a
;; sans face -- so rather than assert a specific installed family, each decorative theme
;; asks racket/draw for a generic family ('roman / 'modern) and names a common system
;; face for it (Georgia / Menlo on macOS); draw's font-matching then falls back to
;; whatever serif/monospace the OS provides if that exact face isn't present.
;; PLT_SKIA_CONTROL_FONT still overrides the face for every theme.
;; These are module-level constants (computed once at load, from `ts` as it is when this
;; module is first instantiated), so a live theme switch (set-current-skia-theme!) changes
;; colours and geometry immediately but not the face/size here -- unchanged from how each
;; theme was built and verified; no existing theme varies its font at runtime either.
(define control-font-face
  (or (getenv "PLT_SKIA_CONTROL_FONT")
      (cond
        [(steampunk-theme?) #f]
        [(medieval-theme?) "Georgia"]
        [(space-theme?) "Menlo"]
        [else (case (system-type)
                [(macosx) ".AppleSystemUIFont"]
                [(windows) "Segoe UI"]
                [else "Sans"])])))
(define control-font-family
  (cond [(steampunk-theme?) 'roman]
        [(medieval-theme?) 'roman]
        [(space-theme?) 'modern]
        [else 'system]))
(define control-font-size (if (medieval-theme?) 14 13))

(define control-font
  (make-font #:size control-font-size #:face control-font-face #:family control-font-family
             #:size-in-pixels? #t))
(define control-font-bold
  (make-font #:size control-font-size #:face control-font-face #:family control-font-family
             #:weight 'semibold #:size-in-pixels? #t))
(define small-control-font
  (make-font #:size (- control-font-size 2) #:face control-font-face #:family control-font-family
             #:size-in-pixels? #t))

(define measure-dc (make-object bitmap-dc% (make-bitmap 1 1)))

;; -> (values w h descent ascent)
(define (text-size s [font control-font])
  (send measure-dc get-text-extent s font #t))

(define (strip-mnemonic s)
  (regexp-replace* #rx"&(.)" (regexp-replace #rx"\t.*$" s "") "\\1"))

;; label: string, bitmap%, or (list bitmap% string position)
(define (label-size label [font control-font])
  (cond
    [(string? label)
     (define-values (w h d a) (text-size (strip-mnemonic label) font))
     (values w h)]
    [(is-a? label bitmap%)
     (values (send label get-width) (send label get-height))]
    [(pair? label)
     (define bm (car label))
     (define-values (tw th) (label-size (cadr label) font))
     (define bw (send bm get-width))
     (define bh (send bm get-height))
     (case (caddr label)
       [(left right) (values (+ bw 4 tw) (max bh th))]
       [else (values (max bw tw) (+ bh 2 th))])]
    [else (values 0 0)]))

;; ------------------------------------------------------------ drawing

;; Draw with the clipping region narrowed to a rectangle (intersected with the
;; current clip, which the surface set to the view's visible area).
(define (call-with-clip dc x y w h thunk)
  (define old (send dc get-clipping-region))
  (define r (make-object region% dc))
  (send r set-rectangle x y (max 0 w) (max 0 h))
  (when old (send r intersect old))
  (send dc set-clipping-region r)
  (dynamic-wind void thunk (lambda () (send dc set-clipping-region old))))

(define transparent-pen (make-pen #:style 'transparent))
(define transparent-brush (make-brush #:style 'transparent))

(define (reset-dc! dc)
  (send dc set-smoothing 'smoothed)
  (send dc set-pen transparent-pen)
  (send dc set-brush transparent-brush)
  (send dc set-font control-font)
  (send dc set-text-foreground (T 'text))
  (send dc set-text-mode 'transparent)
  (send dc set-alpha 1.0))

(define (fill-rrect dc x y w h r color)
  (when (and (> w 0) (> h 0))
    (send dc set-pen transparent-pen)
    (send dc set-brush (make-brush #:color color))
    (if (zero? r)
        (send dc draw-rectangle x y w h)
        (send dc draw-rounded-rectangle x y w h r))))

(define (fill-rect dc x y w h color)
  (fill-rrect dc x y w h 0 color))

(define (stroke-rrect dc x y w h r color [width 1.0])
  (when (and (> w 0) (> h 0))
    (send dc set-pen (make-pen #:color color #:width width))
    (send dc set-brush transparent-brush)
    (define i (/ width 2))
    (if (zero? r)
        (send dc draw-rectangle (+ x i) (+ y i) (- w width) (- h width))
        (send dc draw-rounded-rectangle (+ x i) (+ y i) (- w width) (- h width) r))))

(define (draw-line dc x1 y1 x2 y2 color [width 1.0])
  (send dc set-pen (make-pen #:color color #:width width))
  (send dc draw-line x1 y1 x2 y2))

;; text with its top-left at x,y
(define (draw-text-in dc s x y color [font control-font])
  (send dc set-font font)
  (send dc set-text-foreground color)
  (send dc draw-text s x y #t))

(define (draw-text-centered dc s x y w h color [font control-font])
  (define-values (tw th td ta) (text-size s font))
  (draw-text-in dc s (+ x (/ (- w tw) 2)) (+ y (/ (- h th) 2)) color font))

;; draw a label (string / bitmap / (list bm str pos)) centered in the box
(define (draw-label dc label x y w h color [font control-font] #:align [align 'center])
  (define-values (lw lh) (label-size label font))
  (define lx (case align
               [(left) x]
               [else (+ x (/ (- w lw) 2))]))
  (define ly (+ y (/ (- h lh) 2)))
  (cond
    [(string? label)
     (draw-text-in dc (strip-mnemonic label) lx ly color font)]
    [(is-a? label bitmap%)
     (send dc draw-bitmap label lx ly 'solid color (send label get-loaded-mask))]
    [(pair? label)
     (define bm (car label))
     (define s (strip-mnemonic (cadr label)))
     (define bw (send bm get-width))
     (define bh (send bm get-height))
     (define-values (tw th td ta) (text-size s font))
     (case (caddr label)
       [(left)
        (send dc draw-bitmap bm lx (+ ly (/ (- lh bh) 2)) 'solid color (send bm get-loaded-mask))
        (draw-text-in dc s (+ lx bw 4) (+ ly (/ (- lh th) 2)) color font)]
       [(right)
        (draw-text-in dc s lx (+ ly (/ (- lh th) 2)) color font)
        (send dc draw-bitmap bm (+ lx tw 4) (+ ly (/ (- lh bh) 2)) 'solid color (send bm get-loaded-mask))]
       [(top)
        (send dc draw-bitmap bm (+ lx (/ (- lw bw) 2)) ly 'solid color (send bm get-loaded-mask))
        (draw-text-in dc s (+ lx (/ (- lw tw) 2)) (+ ly bh 2) color font)]
       [else
        (draw-text-in dc s (+ lx (/ (- lw tw) 2)) ly color font)
        (send dc draw-bitmap bm (+ lx (/ (- lw bw) 2)) (+ ly th 2) 'solid color (send bm get-loaded-mask))])]))

;; Focus ring (tokens: focus-width, colour `focus`). `focus-ring` draws it around the
;; rectangle x y w h (radius r), outside it (the classic look: as before, 2 points out);
;; `focus-ring-inside` draws it inside the bounds w x h of a view-filling control, with a
;; hairline of the background colour inside so that it stays visible on accent fills.
(define (focus-ring dc x y w h r)
  (cond
    [(classic-theme?)
     (stroke-rrect dc (- x 2) (- y 2) (+ w 4) (+ h 4) (+ r 2) (T 'focus) 1.5)]
    [else
     (define fw (M 'focus-width))
     (stroke-rrect dc (- x fw) (- y fw) (+ w (* 2 fw)) (+ h (* 2 fw)) (+ r fw) (T 'focus) fw)]))

(define (focus-ring-inside dc w h r)
  (cond
    [(classic-theme?) (focus-ring dc 1 1 (- w 2) (- h 2) r)]
    [else
     (define fw (M 'focus-width))
     (stroke-rrect dc 0 0 w h r (T 'focus) fw)
     (stroke-rrect dc fw fw (- w (* 2 fw)) (- h (* 2 fw)) (max 0 (- r fw)) (T 'focus-gap) 1.0)]))

;; Soft shadow of a rounded rectangle: `spread` points of falloff, offset down by a third
;; of it, built from stacked translucent rounded rectangles (no blur needed, so it draws
;; the same on every backend). `strength` scales the `shadow` colour's alpha.
(define (draw-shadow dc x y w h r spread [strength 1.0])
  (when (and (> spread 0) (> w 0) (> h 0) (not (zero? (send (T 'shadow) alpha))))
    (define base (* strength (send (T 'shadow) alpha)))
    (define n (max 1 (inexact->exact (round spread))))
    (define dy (/ spread 3.0))
    (send dc set-pen (make-pen #:style 'transparent))
    (for ([k (in-range n 0 -1)])
      ;; layer k covers `k` points beyond the box: cumulative alpha falls off quadratically
      (define (tt d) (let ([u (- 1.0 (/ d n))]) (* u u)))
      (define a (* base 0.6 (- (tt (sub1 k)) (tt k))))
      (send dc set-brush (make-brush #:color (make-object color% 0 0 0 (min 1.0 a))))
      (send dc draw-rounded-rectangle (- x k) (+ (- y k) dy) (+ w (* 2 k)) (+ h (* 2 k)) (+ r k)))))

;; a small filled disc: the "rivet" steampunk plates are stamped with at each corner
(define (draw-rivet dc cx cy rr color)
  (send dc set-pen transparent-pen)
  (send dc set-brush (make-brush #:color color))
  (send dc draw-ellipse (- cx rr) (- cy rr) (* 2 rr) (* 2 rr)))

;; The surface of a control: fill, hairline border, then a finish chosen by the token set's
;; 'surface decor (tokens.rkt) from `surface-painters` below. The modern look's finish is a
;; darker bottom edge and a 1 px inner highlight at the top, which give the control depth
;; without a shadow; the decorative themes draw an obviously different geometry (steampunk's
;; riveted plate, medieval's carved groove, space's glowing halo), not just other colours.
;; `edge` is a colour or #f (defaults to the ctrl-edge token).
(define (draw-ctrl-surface dc x y w h r fill border
                           #:edge [edge (T 'ctrl-edge)] #:highlight? [hl? #t])
  (fill-rrect dc x y w h r fill)
  ;; Border width honours the theme's own 'stroke metric (modern/classic/high-contrast
  ;; are all 1.0; medieval's 3.0 and steampunk's 2.0 thicken the outer border).
  (when border (stroke-rrect dc x y w h r border (M 'stroke)))
  ((hash-ref surface-painters (decor-token ts 'surface) paint-edge-surface)
   dc x y w h r border edge hl?))

;; What a surface style adds after the fill and the outer border: (dc x y w h r border edge
;; hl?) -> void. Registered in `surface-painters` under the symbol a token set names in its
;; 'surface decor; an unregistered name falls back to the modern 'edge finish.

;; modern / high contrast: the bottom edge and top highlight (both off when the token set's
;; 'edge? metric is 0, as in high contrast)
(define (paint-edge-surface dc x y w h r border edge hl?)
  (when (and edge (positive? (M 'edge?)) (> h 8))
    (call-with-clip dc x (+ y (- h 1.0)) w 1.0
                    (lambda () (stroke-rrect dc x y w h r edge))))
  (when (and hl? (> h 8) (> w (* 2 r)) (positive? (M 'edge?)))
    (draw-line dc (+ x r) (+ y 1.5) (- (+ x w) r) (+ y 1.5) (T 'highlight) 1.0)))

;; classic: the plain fill and hairline, nothing more
(define (paint-flat-surface dc x y w h r border edge hl?) (void))

;; steampunk: an inner bevel line, then a rivet dot inset from each corner -- a
;; riveted-metal-plate read
(define (paint-plated-surface dc x y w h r border edge hl?)
  (when (and (>= w 40) (>= h 20))
    (define bevel (or edge (T 'ctrl-edge)))
    (when bevel (stroke-rrect dc (+ x 3) (+ y 3) (- w 6) (- h 6) (max 0 (- r 2)) bevel 1.0))
    (define rr (M 'rivet))
    (define inset (+ rr 4))
    (define rc (T 'ctrl-border-strong))
    (draw-rivet dc (+ x inset) (+ y inset) rr rc)
    (draw-rivet dc (- (+ x w) inset) (+ y inset) rr rc)
    (draw-rivet dc (+ x inset) (- (+ y h) inset) rr rc)
    (draw-rivet dc (- (+ x w) inset) (- (+ y h) inset) rr rc)))

;; medieval: a carved groove -- an inset bevel line makes the thick outer border (M 'stroke,
;; drawn by draw-ctrl-surface) read as a double-line carved edge rather than a single fat rule
(define (paint-grooved-surface dc x y w h r border edge hl?)
  (define b (or border edge))
  (when (and b (> w 14) (> h 14))
    (define inset (max 4 (M 'stroke)))
    (stroke-rrect dc (+ x inset) (+ y inset) (- w (* 2 inset)) (- h (* 2 inset))
                  (max 0 (- r 2)) b 1.0)))

;; space: a thin glowing outline in place of a drop shadow -- a few translucent strokes,
;; fading outward, stacked around the (already sharp-cornered) control
(define (paint-halo-surface dc x y w h r border edge hl?)
  (define g (or edge (T 'ctrl-border)))
  (when (and g (> w 4) (> h 4))
    (for ([k (in-list '(1 2 3))])
      (stroke-rrect dc (- x k) (- y k) (+ w (* 2 k)) (+ h (* 2 k)) (+ r k)
                    (with-alpha g (max 0.12 (- 0.55 (* k 0.15)))) 1.0))))

(define surface-painters
  (hasheq 'edge paint-edge-surface
          'flat paint-flat-surface
          'plated paint-plated-surface
          'grooved paint-grooved-surface
          'halo paint-halo-surface))

;; A glowing halo around a rounded rectangle, built the same way as draw-shadow but in
;; `color` instead of the shadow token -- steampunk's stand-in for a flat accent fill on
;; checked/selected controls (a checked checkbox, a selected radio dot, the default
;; button): a soft coloured bloom instead of the modern theme's flat blue fill.
(define (draw-glow dc x y w h r color [spread 5] [strength 0.55])
  (when (and (> spread 0) (> w 0) (> h 0))
    (define cr (send color red)) (define cg (send color green)) (define cb (send color blue))
    (define n (max 1 (inexact->exact (round spread))))
    (send dc set-pen transparent-pen)
    (for ([k (in-range n 0 -1)])
      (define (tt d) (let ([u (- 1.0 (/ d n))]) (* u u)))
      (define a (* strength 0.6 (- (tt (sub1 k)) (tt k))))
      (send dc set-brush (make-brush #:color (make-object color% cr cg cb (min 1.0 a))))
      (send dc draw-rounded-rectangle (- x k) (- y k) (+ w (* 2 k)) (+ h (* 2 k)) (+ r k)))))

;; The accent glow of the token set's 'accent-glow decor: draw-glow in the accent colour behind
;; a checked/selected/default control, or nothing for the themes that have no glow. Callers
;; draw it before the control's own surface and need no per-theme check.
(define (draw-accent-glow dc x y w h r)
  (define g (decor-token ts 'accent-glow))
  (when g (draw-glow dc x y w h r (T 'accent) (car g) (cdr g))))

;; a type-scale role ('caption 'body 'body-strong 'subtitle 'title 'display) as a font
(define type-fonts (make-hasheq))
(define (type-font role)
  (hash-ref! type-fonts role
             (lambda ()
               (define spec (hash-ref type-scale role (hash-ref type-scale 'body)))
               (make-font #:size (car spec) #:face control-font-face #:family control-font-family
                          #:weight (caddr spec) #:size-in-pixels? #t))))

(define (draw-check-mark dc x y s color)
  ;; a check mark within the s x s box at x,y
  (send dc set-pen (make-pen #:color color #:width (max 1.5 (/ s 8)) #:cap 'round #:join 'round))
  (send dc set-brush transparent-brush)
  (send dc draw-lines (list (cons (+ x (* s 0.22)) (+ y (* s 0.52)))
                            (cons (+ x (* s 0.42)) (+ y (* s 0.72)))
                            (cons (+ x (* s 0.78)) (+ y (* s 0.30))))))

;; a small "v" chevron centered at cx, cy; dir: 'down 'up 'left 'right
(define (draw-chevron dc cx cy size color [dir 'down])
  (send dc set-pen (make-pen #:color color #:width 1.5 #:cap 'round #:join 'round))
  (send dc set-brush transparent-brush)
  (define s (/ size 2))
  (define q (/ size 4))
  (send dc draw-lines
        (case dir
          [(down) (list (cons (- cx s) (- cy q)) (cons cx (+ cy q)) (cons (+ cx s) (- cy q)))]
          [(up) (list (cons (- cx s) (+ cy q)) (cons cx (- cy q)) (cons (+ cx s) (+ cy q)))]
          [(right) (list (cons (- cx q) (- cy s)) (cons (+ cx q) cy) (cons (- cx q) (+ cy s)))]
          [else (list (cons (+ cx q) (- cy s)) (cons (- cx q) cy) (cons (+ cx q) (+ cy s)))])))
