#lang racket/base
;; Marked (composing) text of an input method or a dead key, shown inline at the
;; caret of the focused control until it is committed (then it arrives as an
;; ordinary 'text event) or cancelled.
;;
;; racket/gui has no notion of marked text, so the platform shows it itself: an
;; overlay view over the root view, placed at the caret of the focused editor
;; (editor-canvas%, text-field%, ...; for other controls at their top-left),
;; drawn like the editor's text with the IME's current clause underlined thickly.
;; The caret's screen rectangle is also reported to the host, which places the
;; OS's candidate window there (firstRectForCharacterRange: / UITextInput).
(require racket/class
         racket/draw
         "local.rkt"
         "view.rkt"
         "theme.rkt")

(provide (protect-out marked-text%))

(define PAD 2)

(define marked-text%
  (class object%
    (init-field root)            ; the surface's root view
    (super-new)

    (define text "")
    (define sel-start 0)
    (define sel-len 0)
    (define font (make-font #:size 13))
    (define caret-rect #f)       ; (vector x y w h) in root points, or #f

    (define view (new view% [draw-proc (lambda (dc w h) (draw dc w h))]))
    (send view set-hit? #f)

    (define/public (get-text) text)
    ;; the caret of wx as #(x y w h) in root points (no composition needed)
    (define/public (caret-rect-of wx)
      (define-values (x y lh f) (caret-of wx))
      (vector x y 1 lh))
    (define/public (get-caret-rect) caret-rect)
    (define/public (active?) (positive? (string-length text)))

    ;; wx: the focused wx window (or #f); s: marked text ("" = none); sel: its selection
    (define/public (set-marked! wx s start len)
      (set! text s)
      (set! sel-start (max 0 (min start (string-length s))))
      (set! sel-len (max 0 (min len (- (string-length s) sel-start))))
      (cond
        [(active?)
         (define-values (x y lh f) (caret-of wx))
         (set! font f)
         (define-values (tw th) (text-size text font))
         (define w (+ tw (* 2 PAD)))
         (define h (max lh (+ th 2)))
         (send view set-frame x y w h)
         (set! caret-rect (vector (+ x tw) y 1 h))
         (unless (send view get-superview)
           (send root add-subview view))
         (send view set-needs-display)]
        [else
         (set! caret-rect #f)
         (when (send view get-superview)
           (send view remove-from-superview))]))

    (define/private (draw dc w h)
      (send dc set-pen "black" 1 'transparent)
      (send dc set-brush (T 'field) 'solid)
      (send dc draw-rectangle 0 0 w h)
      (send dc set-font font)
      (send dc set-text-foreground (T 'text))
      (define-values (tw th d a) (send dc get-text-extent text font))
      (define ty (max 0 (- h th 1)))
      (send dc draw-text text PAD ty)
      ;; the whole composition underlined thinly, the IME's current clause thickly
      (define (x-at i) (let-values ([(w _h _d _a) (send dc get-text-extent (substring text 0 i) font)]) (+ PAD w)))
      (send dc set-brush (T 'text) 'solid)
      (send dc draw-rectangle PAD (- h 2) tw 1)
      (when (positive? sel-len)
        (define x0 (x-at sel-start))
        (define x1 (x-at (+ sel-start sel-len)))
        (send dc draw-rectangle x0 (- h 3) (- x1 x0) 2)))

    ;; caret of the focused wx window in root points: (values x y line-height font)
    (define/private (caret-of wx)
      (define (fallback)
        (define v (and wx (send wx get-content-view)))
        (define-values (x y) (if v (send v to-root 2 2) (values 2 2)))
        (values x y 18 (make-font #:size 13)))
      (cond
        [(and wx (object-method-arity-includes? wx 'get-editor 0) (send wx get-editor))
         => (lambda (ed)
              (with-handlers ([exn:fail? (lambda (e) (fallback))])
                (define admin (send ed get-admin))
                (define pos (if (object-method-arity-includes? ed 'get-start-position 0)
                                (send ed get-start-position)
                                0))
                (define xb (box 0.0)) (define yb (box 0.0))
                (define bb (box 0.0))
                (send ed position-location pos xb yb #t)
                (send ed position-location pos #f bb #f)
                (define dx (box 0.0)) (define dy (box 0.0))
                (send admin get-dc dx dy)
                (define v (send wx get-content-view))
                (define-values (rx ry) (send v to-root (- (unbox xb) (unbox dx)) (- (unbox yb) (unbox dy))))
                (define f (let ([s (send ed get-style-list)])
                            (and s (let ([st (send s find-named-style "Standard")])
                                     (and st (send st get-font))))))
                (values (inexact->exact (floor rx)) (inexact->exact (floor ry))
                        (max 10 (inexact->exact (ceiling (- (unbox bb) (unbox yb)))))
                        (or f (make-font #:size 13)))))]
        [else (fallback)]))))

(define measure-dc (make-object bitmap-dc% (make-bitmap 1 1)))
(define (text-size s font)
  (define-values (w h d a) (send measure-dc get-text-extent s font))
  (values (inexact->exact (ceiling w)) (inexact->exact (ceiling h))))
