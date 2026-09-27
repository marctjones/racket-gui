#lang racket/base
;; Design tokens of the skia platform (racket-skia #16, F1; plans/modern-ide.md section 8).
;;
;; The only place where colours, type, spacing, corner radii, elevation, focus-ring
;; geometry and motion durations are defined. theme.rkt selects a token set for the
;; current environment and every self-drawn control draws from it, so all controls share
;; radii, heights, padding, focus ring, hover/pressed/disabled states and accent colour.
;;
;; A token set is chosen by (variant, scheme, contrast, os):
;;   variant  'modern (default) or 'classic (the pre-token look; PLT_SKIA_THEME=classic)
;;   scheme   'light or 'dark (PLT_SKIA_THEME=light|dark, else the host's appearance)
;;   contrast 'normal or 'high (host / PLT_SKIA_HIGH_CONTRAST=1; ignored by classic)
;;   os       'macosx (radii 6/10, 28 px controls) or anything else (4/8, Fluent)
;;
;; This module is pure (no host, no drawing) so that it can be unit-tested and its palettes
;; checked for contrast (see contrast-ratio; tokens-test.rkt).
;;
;; GEOMETRY TIERS (racket-skia widget-tiers): a second axis, independent of (variant scheme
;; contrast os) above, selected by PLT_SKIA_WIDGET_TIER (theme.rkt's `widget-tier`):
;;   compatible (default)  today's exact metrics -- a pure rename, zero behaviour change.
;;                          Every control's bounding box is byte-identical to what shipped
;;                          before this axis existed (tokens-test.rkt asserts the overlay is
;;                          empty for every variant x scheme x contrast x os).
;;   refined                modest geometric loosening: more internal padding, slightly
;;                          taller controls, more room between grouped controls. Not a
;;                          redesign -- the same shapes, less cramped. NOT compatibility-
;;                          tested; existing layouts may need adjusting (see SKIA.md).
;;   redesigned              full geometric freedom (toggle-switch check boxes, pill default
;;                          buttons, generous proportions); explicitly not compatibility-
;;                          tested, nothing existing depends on it.
;; `tier` only ever overlays *metrics*; colours are unaffected by it.
(provide tokens
         token-variants
         widget-tiers
         color-token
         metric-token
         color-tuple
         contrast-ratio
         color-pairs-to-check
         type-scale
         motion-token
         (struct-out tokset))

;; colors are (vector r g b a) with a in 0.0 .. 1.0; theme.rkt turns them into color%
;; `tier` is appended (not inserted) so existing positional/struct-copy call sites that
;; predate this axis keep working; it defaults to 'compatible below in `tokens`.
(struct tokset (variant scheme contrast os colors metrics tier) #:transparent)

(define (rgb r g b) (vector r g b 1.0))
(define (rgba a r g b) (vector r g b (/ a 255.0)))

;; ---------------------------------------------------------------- colours
;; Roles (light / dark / high contrast light / high contrast dark). The Fluent values
;; of the original theme (racket-skia gallery/ui.rkt) seed the modern palettes; the
;; *-edge and highlight roles are the additions that give controls depth.

(define light-colors
  (hasheq
   ;; surfaces
   'bg (rgb #xF3 #xF3 #xF3)          ; bg.window
   'card (rgb #xFF #xFF #xFF)        ; bg.surface
   'card-alt (rgb #xFA #xFA #xFA)    ; bg.surface.alt (sidebar, console)
   'card-border (rgb #xE3 #xE3 #xE3) ; border
   'window-border (rgb #xA8 #xA8 #xA8)
   'field (rgb #xFF #xFF #xFF)
   ;; text
   'text (rgb #x1B #x1B #x1B) 'text2 (rgb #x60 #x60 #x60) 'text-dis (rgb #xA6 #xA6 #xA6)
   ;; controls
   'ctrl (rgb #xFF #xFF #xFF) 'ctrl-hover (rgb #xF6 #xF6 #xF7) 'ctrl-press (rgb #xEB #xEB #xED)
   'ctrl-dis (rgb #xF4 #xF4 #xF4)
   'ctrl-border (rgb #xD6 #xD6 #xD9) 'ctrl-edge (rgb #xBC #xBC #xC2)   ; edge: the darker bottom line
   'ctrl-border-strong (rgb #x86 #x86 #x86) 'track (rgb #xD2 #xD2 #xD7)
   'highlight (rgba #x90 255 255 255)                                ; 1 px inner top highlight
   ;; accent
   'accent (rgb #x00 #x67 #xC0) 'accent-hover (rgb #x19 #x75 #xC5)
   'accent-press (rgb #x31 #x85 #xCC) 'accent-dis (rgb #xC6 #xC6 #xC6)
   'accent-edge (rgb #x00 #x4F #x96) 'on-accent (rgb #xFF #xFF #xFF)
   ;; menus, selection, focus
   'menu (rgb #xFB #xFB #xFB) 'menu-border (rgb #xD6 #xD6 #xD6)
   'sub-hover (rgba #x0F 0 0 0) 'sub-press (rgba #x1A 0 0 0)
   'sel (rgba #x55 #x00 #x67 #xC0) 'sel-solid (rgb #x00 #x67 #xC0)
   'focus (rgb #x1B #x1B #x1B) 'focus-gap (rgb #xFF #xFF #xFF)
   ;; overlays
   'shadow (rgba #x40 0 0 0) 'scrim (rgba #x55 0 0 0)
   'scroll-thumb (rgba #x9E 0 0 0) 'scroll-track (rgba #x10 0 0 0)
   ;; status
   'close-hover (rgb #xC4 #x2B #x1C)
   'status-error (rgb #xC4 #x2B #x1C) 'status-warn (rgb #x9D #x5D #x00)
   'status-ok (rgb #x0F #x7B #x0F) 'status-info (rgb #x00 #x67 #xC0)))

(define dark-colors
  (hasheq
   'bg (rgb #x20 #x20 #x20) 'card (rgb #x2B #x2B #x2B) 'card-alt (rgb #x2C #x2C #x2C)
   'card-border (rgb #x3A #x3A #x3A) 'window-border (rgb #x5C #x5C #x5C)
   'field (rgb #x1E #x1E #x1E)
   'text (rgb #xFF #xFF #xFF) 'text2 (rgb #xC6 #xC6 #xC6) 'text-dis (rgb #x77 #x77 #x77)
   'ctrl (rgb #x38 #x38 #x3A) 'ctrl-hover (rgb #x40 #x40 #x43) 'ctrl-press (rgb #x2E #x2E #x30)
   'ctrl-dis (rgb #x2A #x2A #x2A)
   'ctrl-border (rgb #x4C #x4C #x50) 'ctrl-edge (rgb #x2A #x2A #x2C)
   'ctrl-border-strong (rgb #x9A #x9A #x9A) 'track (rgb #x58 #x58 #x5D)
   'highlight (rgba #x14 255 255 255)
   'accent (rgb #x60 #xCD #xFF) 'accent-hover (rgb #x52 #xB9 #xE6)
   'accent-press (rgb #x47 #xA5 #xCC) 'accent-dis (rgb #x47 #x47 #x47)
   'accent-edge (rgb #x3B #x9F #xD1) 'on-accent (rgb #x00 #x00 #x00)
   'menu (rgb #x2C #x2C #x2E) 'menu-border (rgb #x48 #x48 #x48)
   'sub-hover (rgba #x14 255 255 255) 'sub-press (rgba #x20 255 255 255)
   'sel (rgba #x66 #x60 #xCD #xFF) 'sel-solid (rgb #x1F #x5F #x8F)
   'focus (rgb #xFF #xFF #xFF) 'focus-gap (rgb #x20 #x20 #x20)
   'shadow (rgba #x70 0 0 0) 'scrim (rgba #x77 0 0 0)
   'scroll-thumb (rgba #x9E 255 255 255) 'scroll-track (rgba #x18 255 255 255)
   'close-hover (rgb #xC4 #x2B #x1C)
   'status-error (rgb #xFF #x99 #xA4) 'status-warn (rgb #xFC #xE1 #x00)
   'status-ok (rgb #x6C #xCB #x5F) 'status-info (rgb #x60 #xCD #xFF)))

;; High contrast: black on white, or white on black; accent blue / yellow; no shadows;
;; borders are full strength so that every control has a visible outline.
(define hc-light-colors
  (let ([k (rgb 0 0 0)] [w (rgb 255 255 255)] [blue (rgb 0 0 #xFF)])
    (hasheq
     'bg w 'card w 'card-alt w 'card-border k 'window-border k 'field w
     'text k 'text2 k 'text-dis (rgb #x59 #x59 #x59)
     'ctrl w 'ctrl-hover (rgb #xE0 #xE0 #xE0) 'ctrl-press (rgb #xC0 #xC0 #xC0) 'ctrl-dis w
     'ctrl-border k 'ctrl-edge k 'ctrl-border-strong k 'track (rgb #xA0 #xA0 #xA0) 'highlight (rgba 0 255 255 255)
     'accent blue 'accent-hover (rgb 0 0 #xD0) 'accent-press (rgb 0 0 #xA0) 'accent-dis (rgb #x59 #x59 #x59)
     'accent-edge k 'on-accent w
     'menu w 'menu-border k 'sub-hover (rgba #x30 0 0 0) 'sub-press (rgba #x50 0 0 0)
     'sel (rgba #x60 0 0 #xFF) 'sel-solid blue
     'focus k 'focus-gap w
     'shadow (rgba 0 0 0 0) 'scrim (rgba #x99 0 0 0)
     'scroll-thumb (rgba #xC0 0 0 0) 'scroll-track (rgba #x30 0 0 0)
     'close-hover (rgb #xC4 #x2B #x1C)
     'status-error (rgb #xC0 0 0) 'status-warn (rgb #x80 #x40 0)
     'status-ok (rgb 0 #x60 0) 'status-info blue)))

(define hc-dark-colors
  (let ([k (rgb 0 0 0)] [w (rgb 255 255 255)] [yellow (rgb 255 255 0)])
    (hasheq
     'bg k 'card k 'card-alt k 'card-border w 'window-border w 'field k
     'text w 'text2 w 'text-dis (rgb #xA6 #xA6 #xA6)
     'ctrl k 'ctrl-hover (rgb #x30 #x30 #x30) 'ctrl-press (rgb #x50 #x50 #x50) 'ctrl-dis k
     'ctrl-border w 'ctrl-edge w 'ctrl-border-strong w 'track (rgb #x70 #x70 #x70) 'highlight (rgba 0 255 255 255)
     'accent yellow 'accent-hover (rgb #xE0 #xE0 0) 'accent-press (rgb #xB0 #xB0 0) 'accent-dis (rgb #xA6 #xA6 #xA6)
     'accent-edge w 'on-accent k
     'menu k 'menu-border w 'sub-hover (rgba #x40 255 255 255) 'sub-press (rgba #x60 255 255 255)
     'sel (rgba #x70 255 255 0) 'sel-solid (rgb #x40 #x40 0)
     'focus w 'focus-gap k
     'shadow (rgba 0 0 0 0) 'scrim (rgba #xB0 0 0 0)
     'scroll-thumb (rgba #xE0 255 255 255) 'scroll-track (rgba #x40 255 255 255)
     'close-hover (rgb #xC4 #x2B #x1C)
     'status-error (rgb #xFF #x66 #x66) 'status-warn yellow
     'status-ok (rgb #x66 #xFF #x66) 'status-info (rgb #x66 #xCC #xFF))))

;; The classic palettes are the original theme's, unchanged (PLT_SKIA_THEME=classic).
(define (classic-of modern)
  (for/fold ([h modern]) ([(k v) (in-hash
                                  (hasheq 'track (rgb #xD2 #xD2 #xD2) 'ctrl (rgb #xFD #xFD #xFD) 'ctrl-hover (rgb #xF6 #xF6 #xF6)
                                          'ctrl-press (rgb #xEE #xEE #xEE) 'ctrl-border (rgb #xD2 #xD2 #xD2)
                                          'menu (rgb #xFA #xFA #xFA)
                                          'sub-hover (rgba #x0D 0 0 0) 'sub-press (rgba #x18 0 0 0)))])
    (hash-set h k v)))
(define classic-light-colors (classic-of light-colors))
(define classic-dark-colors
  (for/fold ([h dark-colors]) ([(k v) (in-hash
                                       (hasheq 'track (rgb #x48 #x48 #x48) 'ctrl (rgb #x34 #x34 #x34) 'ctrl-hover (rgb #x3B #x3B #x3B)
                                               'ctrl-press (rgb #x2A #x2A #x2A) 'ctrl-border (rgb #x48 #x48 #x48)
                                               'menu (rgb #x2C #x2C #x2C)
                                               'sub-hover (rgba #x12 255 255 255) 'sub-press (rgba #x1E 255 255 255)))])
    (hash-set h k v)))

;; ---------------------------------------------------------------- metrics
;; Numbers are in points (pixels at scale 1). Per-OS variants override a small subset.
;; `kind` tags: radius, size, space, stroke, elevation, type, motion.

(define (modern-metrics os)
  (define mac? (eq? os 'macosx))
  (hasheq
   ;; corner radii
   'radius-ctrl (if mac? 6 4)          ; buttons, choices, fields, list boxes
   'radius-item (if mac? 5 4)          ; rows: menu items, list rows, tab hover
   'radius-card (if mac? 10 8)         ; group boxes, panels
   'radius-menu (if mac? 10 8)         ; menus and popups
   'radius-box (if mac? 5 4)           ; check box
   ;; sizes
   'ctrl-height (if mac? 28 32)        ; the height controls are drawn to when not stretched
   'button-min-width 72
   'button-pad-x 16 'button-pad-y 7
   'box-size 18                        ; check box / radio button
   'box-gap 8                          ; box to its label
   'row-gap 6                          ; between radio items
   'slider-thumb 18 'slider-track 4
   'gauge-height 6                     ; the bar (its view is 12 high)
   'tab-height 34 'tab-pad 14
   'menu-item-height 28 'menu-pad 4 'menu-sep-height 9
   'scrollbar-thumb 4 'scrollbar-thumb-hot 6
   ;; a text/combo field's inner margin (canvas.rkt draw-field-frame: control-border/combo
   ;; x- and y-margin) and a list row's vertical padding beyond the text height
   ;; (list-box.rkt row-h); both were literals before the tier axis (racket-skia widget-tiers)
   ;; gave them names, at their historical values, so `compatible` is unaffected.
   'field-pad 3 'list-row-pad 8
   ;; strokes
   'stroke 1.0 'focus-width 2.0 'focus-gap 1.0
   ;; elevation: shadow spread in points, and its alpha scale
   'elev-ctrl 2 'elev-menu 14 'elev-dialog 28
   ;; motion (ms): hover/press feedback, menus, dialogs
   'motion-fast 100 'motion-menu-in 120 'motion-menu-out 100
   'motion-dialog-in 150 'motion-dialog-out 120
   ;; flags (1 = on)
   'edge? 1 'shadows? 1
   ;; shape (redesigned tier only; 'compatible and 'refined always draw the classic shapes)
   'checkbox-style 'box 'button-shape 'rect 'field-style 'plain))

(define (classic-metrics)
  (hasheq
   'radius-ctrl 4 'radius-item 4 'radius-card 6 'radius-menu 6 'radius-box 4
   'ctrl-height 28
   'button-min-width 72 'button-pad-x 16 'button-pad-y 7
   'box-size 18 'box-gap 8 'row-gap 6
   'slider-thumb 18 'slider-track 4
   'gauge-height 4
   'tab-height 34 'tab-pad 14
   'menu-item-height 28 'menu-pad 4 'menu-sep-height 9
   'scrollbar-thumb 4 'scrollbar-thumb-hot 6
   'field-pad 3 'list-row-pad 8
   'stroke 1.0 'focus-width 1.5 'focus-gap 0.0
   'elev-ctrl 0 'elev-menu 0 'elev-dialog 0
   'motion-fast 100 'motion-menu-in 120 'motion-menu-out 100
   'motion-dialog-in 150 'motion-dialog-out 120
   'edge? 0 'shadows? 0
   'checkbox-style 'box 'button-shape 'rect 'field-style 'plain))

;; high contrast: no soft shadows, stronger focus ring
(define (hc-metrics os)
  (for/fold ([h (modern-metrics os)]) ([(k v) (in-hash (hasheq 'focus-width 3.0 'elev-ctrl 0 'elev-menu 0
                                                              'elev-dialog 0 'shadows? 0 'edge? 0
                                                              'stroke 1.0))])
    (hash-set h k v)))

;; ---------------------------------------------------------------- widget geometry tiers
;; PLT_SKIA_WIDGET_TIER, independent of (variant scheme contrast os). Each overlay is a set
;; of *additive* deltas over whichever base metrics were already chosen (modern, classic or
;; hc), applied by key; a key the overlay doesn't mention is untouched. `compatible`'s
;; overlay is empty -- tokens-test.rkt checks that applying it changes nothing, for every
;; variant x scheme x contrast x os, so this axis can never silently change existing output.
;; Never overlay focus-width/stroke/elev-*/motion-*/edge?/shadows? here: those are look
;; (classic/hc) concerns, not tier concerns, and high-contrast's stronger focus ring must
;; survive every tier.
(define (refined-deltas)
  (hasheq 'ctrl-height 6 'button-min-width 8 'button-pad-x 6 'button-pad-y 3
          'box-size 2 'box-gap 4 'row-gap 4
          'slider-thumb 2 'slider-track 1 'gauge-height 2
          'tab-height 6 'tab-pad 6
          'menu-item-height 4 'menu-pad 2 'menu-sep-height 2
          'scrollbar-thumb 1 'scrollbar-thumb-hot 1
          'field-pad 2 'list-row-pad 6
          'radius-ctrl 1 'radius-card 2 'radius-item 1))

(define (redesigned-deltas)
  (hasheq 'ctrl-height 14 'button-min-width 28 'button-pad-x 14 'button-pad-y 7
          'box-size 6 'box-gap 6 'row-gap 8
          'slider-thumb 6 'slider-track 2 'gauge-height 4
          'tab-height 12 'tab-pad 10
          'menu-item-height 8 'menu-pad 4 'menu-sep-height 3
          'scrollbar-thumb 2 'scrollbar-thumb-hot 2
          'field-pad 7 'list-row-pad 10
          'radius-ctrl 10 'radius-card 6 'radius-item 4 'radius-box 3
          ;; shape: overwritten (not additive) -- widgets branch on these
          'checkbox-style 'toggle 'button-shape 'pill 'field-style 'floating-label))

(define (apply-tier-overlay metrics tier)
  (case tier
    [(refined) (for/fold ([h metrics]) ([(k dv) (in-hash (refined-deltas))])
                 (hash-update h k (lambda (v) (+ v dv)) 0))]
    [(redesigned)
     (for/fold ([h metrics]) ([(k dv) (in-hash (redesigned-deltas))])
       (hash-set h k (if (symbol? dv) dv (+ (hash-ref h k 0) dv))))]
    [else metrics])) ; 'compatible: no overlay

(define widget-tiers '(compatible refined redesigned))
(define token-variants '(modern classic))

;; (tokens variant scheme contrast os [#:tier tier]) -> tokset. `tier` defaults to
;; 'compatible, which is a no-op overlay: callers that predate the widget-tiers axis
;; (and all four positional args) get exactly what they got before it existed.
(define (tokens variant scheme contrast os #:tier [tier 'compatible])
  (define classic? (eq? variant 'classic))
  (define hc? (and (not classic?) (eq? contrast 'high)))
  (define dark? (eq? scheme 'dark))
  (define base-metrics
    (cond [classic? (classic-metrics)]
          [hc? (hc-metrics os)]
          [else (modern-metrics os)]))
  (tokset (if classic? 'classic 'modern) (if dark? 'dark 'light) (if hc? 'high 'normal) os
          (cond [classic? (if dark? classic-dark-colors classic-light-colors)]
                [hc? (if dark? hc-dark-colors hc-light-colors)]
                [else (if dark? dark-colors light-colors)])
          (apply-tier-overlay base-metrics tier)
          tier))

(define (color-tuple ts key) (hash-ref (tokset-colors ts) key))
(define (color-token ts key) (color-tuple ts key))
(define (metric-token ts key) (hash-ref (tokset-metrics ts) key))

;; motion: milliseconds, zero when Reduce Motion is on
(define (motion-token ts key reduce-motion?)
  (if reduce-motion? 0 (metric-token ts key)))

;; ---------------------------------------------------------------- type scale
;; role -> (list size line-height weight); the UI font is the system font (theme.rkt)
(define type-scale
  (hasheq 'caption '(12 16 normal)
          'body '(13 18 normal)
          'body-strong '(13 18 semibold)
          'subtitle '(16 22 semibold)
          'title '(20 28 semibold)
          'display '(28 36 semibold)))

;; ---------------------------------------------------------------- contrast
(define (lin c) ; c in 0..255
  (define s (/ c 255.0))
  (if (<= s 0.03928) (/ s 12.92) (expt (/ (+ s 0.055) 1.055) 2.4)))
(define (luminance c)
  (+ (* 0.2126 (lin (vector-ref c 0))) (* 0.7152 (lin (vector-ref c 1))) (* 0.0722 (lin (vector-ref c 2)))))
;; composite `fg` over the opaque `bg`
(define (over fg bg)
  (define a (vector-ref fg 3))
  (vector-immutable (+ (* a (vector-ref fg 0)) (* (- 1 a) (vector-ref bg 0)))
                    (+ (* a (vector-ref fg 1)) (* (- 1 a) (vector-ref bg 1)))
                    (+ (* a (vector-ref fg 2)) (* (- 1 a) (vector-ref bg 2))) 1.0))
(define (contrast-ratio fg bg)
  (define f (over fg bg))
  (define l1 (luminance f))
  (define l2 (luminance bg))
  (/ (+ (max l1 l2) 0.05) (+ (min l1 l2) 0.05)))

;; (list fg bg minimum-ratio): the pairs every token set must satisfy (WCAG 2.1 AA: 4.5:1
;; for text, 3:1 for UI components). Disabled text is exempt.
(define color-pairs-to-check
  '((text bg 4.5) (text card 4.5) (text ctrl 4.5) (text field 4.5) (text menu 4.5)
    (text2 bg 4.5) (text2 card 4.5) (text2 ctrl 4.5)
    (on-accent accent 4.5)
    (accent bg 3.0) (accent card 3.0)
    (ctrl-border-strong card 3.0) (focus bg 3.0) (focus card 3.0)))
