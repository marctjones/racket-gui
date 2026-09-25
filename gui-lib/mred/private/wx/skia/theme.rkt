#lang racket/base
;; The look of the self-drawn controls: Fluent light/dark colors and metrics
;; (ported from racket-skia/gallery/ui.rkt, itself following Avalonia's Fluent
;; theme), and small drawing helpers over racket/draw's dc<%>, so every pixel
;; goes through racket/draw (Cairo today, Skia with the draw shim).
(require racket/class
         racket/draw
         "the-host.rkt")

(provide (protect-out T
                      dark-theme?
                      refresh-theme!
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
                      draw-check-mark
                      draw-chevron
                      draw-label
                      label-size
                      strip-mnemonic
                      call-with-clip
                      mix))

(define (rgb r g b) (make-object color% r g b 1.0))
(define (rgba a r g b) (make-object color% r g b (/ a 255.0)))

(define light
  (hasheq 'bg (rgb #xF3 #xF3 #xF3) 'card (rgb #xFF #xFF #xFF) 'card-border (rgb #xE3 #xE3 #xE3)
          'window-border (rgb #xA8 #xA8 #xA8)
          'text (rgb #x1B #x1B #x1B) 'text2 (rgb #x60 #x60 #x60) 'text-dis (rgb #xA6 #xA6 #xA6)
          'ctrl (rgb #xFD #xFD #xFD) 'ctrl-hover (rgb #xF6 #xF6 #xF6) 'ctrl-press (rgb #xEE #xEE #xEE)
          'ctrl-dis (rgb #xF4 #xF4 #xF4) 'ctrl-border (rgb #xD2 #xD2 #xD2)
          'ctrl-border-strong (rgb #x86 #x86 #x86)
          'accent (rgb #x00 #x67 #xC0) 'accent-hover (rgb #x19 #x75 #xC5)
          'accent-press (rgb #x31 #x85 #xCC) 'accent-dis (rgb #xC6 #xC6 #xC6)
          'on-accent (rgb #xFF #xFF #xFF)
          'menu (rgb #xFA #xFA #xFA) 'menu-border (rgb #xD6 #xD6 #xD6)
          'sub-hover (rgba #x0D 0 0 0) 'sub-press (rgba #x18 0 0 0)
          'sel (rgba #x55 #x00 #x67 #xC0) 'sel-solid (rgb #x00 #x67 #xC0) 'focus (rgb #x1B #x1B #x1B)
          'shadow (rgba #x40 0 0 0) 'scrim (rgba #x55 0 0 0)
          'scroll-thumb (rgba #x9E 0 0 0) 'scroll-track (rgba #x10 0 0 0)
          'field (rgb #xFF #xFF #xFF)
          'close-hover (rgb #xC4 #x2B #x1C)))
(define dark
  (hasheq 'bg (rgb #x20 #x20 #x20) 'card (rgb #x2B #x2B #x2B) 'card-border (rgb #x3A #x3A #x3A)
          'window-border (rgb #x5C #x5C #x5C)
          'text (rgb #xFF #xFF #xFF) 'text2 (rgb #xC6 #xC6 #xC6) 'text-dis (rgb #x77 #x77 #x77)
          'ctrl (rgb #x34 #x34 #x34) 'ctrl-hover (rgb #x3B #x3B #x3B) 'ctrl-press (rgb #x2A #x2A #x2A)
          'ctrl-dis (rgb #x2A #x2A #x2A) 'ctrl-border (rgb #x48 #x48 #x48)
          'ctrl-border-strong (rgb #x9A #x9A #x9A)
          'accent (rgb #x60 #xCD #xFF) 'accent-hover (rgb #x52 #xB9 #xE6)
          'accent-press (rgb #x47 #xA5 #xCC) 'accent-dis (rgb #x47 #x47 #x47)
          'on-accent (rgb #x00 #x00 #x00)
          'menu (rgb #x2C #x2C #x2C) 'menu-border (rgb #x48 #x48 #x48)
          'sub-hover (rgba #x12 255 255 255) 'sub-press (rgba #x1E 255 255 255)
          'sel (rgba #x66 #x60 #xCD #xFF) 'sel-solid (rgb #x1F #x5F #x8F) 'focus (rgb #xFF #xFF #xFF)
          'shadow (rgba #x70 0 0 0) 'scrim (rgba #x77 0 0 0)
          'scroll-thumb (rgba #x9E 255 255 255) 'scroll-track (rgba #x18 255 255 255)
          'field (rgb #x1E #x1E #x1E)
          'close-hover (rgb #xC4 #x2B #x1C)))

;; The theme follows the host's light/dark setting; it is an immutable table,
;; re-read when the host reports an appearance change.
(define theme (if (send the-host dark-mode?) dark light))
(define (refresh-theme!)
  (set! theme (if (send the-host dark-mode?) dark light)))
(define (T k) (hash-ref theme k))
(define (dark-theme?) (eq? theme dark))

(define (mix c1 c2 t)
  (define (m a b) (inexact->exact (round (+ (* a (- 1 t)) (* b t)))))
  (make-object color%
    (m (send c1 red) (send c2 red))
    (m (send c1 green) (send c2 green))
    (m (send c1 blue) (send c2 blue))
    (+ (* (send c1 alpha) (- 1 t)) (* (send c2 alpha) t))))

;; ------------------------------------------------------------ fonts

(define control-font-face
  (or (getenv "PLT_SKIA_CONTROL_FONT")
      (case (system-type)
        [(macosx) ".AppleSystemUIFont"]
        [(windows) "Segoe UI"]
        [else "Sans"])))
(define control-font-size 13)

(define control-font
  (make-font #:size control-font-size #:face control-font-face #:family 'system
             #:size-in-pixels? #t))
(define control-font-bold
  (make-font #:size control-font-size #:face control-font-face #:family 'system
             #:weight 'semibold #:size-in-pixels? #t))
(define small-control-font
  (make-font #:size (- control-font-size 2) #:face control-font-face #:family 'system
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

(define (focus-ring dc x y w h r)
  (stroke-rrect dc (- x 2) (- y 2) (+ w 4) (+ h 4) (+ r 2) (T 'focus) 1.5))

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
