#lang racket/base
;; A self-drawn scroll bar. It is not a wx window: its view's input target is
;; the scroller itself, which implements the small protocol surface.rkt uses
;; (deliver-mouse, window-point-to-view, ...), and it reports changes to its
;; owner through `on-change` (kind: 'line-up 'line-down 'page-up 'page-down 'thumb).
(require racket/class
         "local.rkt"
         "view.rkt"
         "theme.rkt"
         "../common/event.rkt")

(provide (protect-out scroller%
                      SCROLL-WIDTH))

(define SCROLL-WIDTH 14)
(define ARROW 0) ; Fluent-style bars have no arrow buttons

(define scroller%
  (class object%
    (init-field owner              ; object with get-eventspace, deliver-key, is-enabled-to-root?
                vertical?
                on-change)         ; (kind) -> void, called in the eventspace thread
    (define range 1)
    (define page 1)
    (define pos 0)
    (define enabled? #t)
    (define hover? #f)
    (define drag #f)               ; #f or (cons start-mouse start-pos)

    (super-new)

    (define view (new view% [draw-proc (lambda (dc w h) (draw dc w h))]))
    (send view set-wx this)
    (define/public (get-view) view)

    (define/public (get-range) range)
    (define/public (get-page) page)
    (define/public (get-pos) pos)
    (define/public (set-range v) (set! range (max 0 v)) (set! pos (min pos range)) (send view set-needs-display))
    (define/public (set-page v) (set! page (max 1 v)) (send view set-needs-display))
    (define/public (set-pos v) (set! pos (max 0 (min range v))) (send view set-needs-display))
    (define/public (set-enabled on?) (set! enabled? on?) (send view set-needs-display))

    (define/private (len) (if vertical? (send view get-height) (send view get-width)))
    ;; thumb start and length along the bar
    (define/private (thumb)
      (define L (max 1 (- (len) (* 2 ARROW))))
      (define total (+ range page))
      (define tl (if (zero? range) L (max 20 (min L (* L (/ page (max 1 total)))))))
      (define ts (if (zero? range) 0 (* (- L tl) (/ pos range))))
      (values (+ ARROW ts) tl))

    (define/private (draw dc w h)
      ;; Fluent style: the track only shows when there is something to scroll
      ;; (modern look: the track appears when the pointer is over the bar or the thumb is dragged)
      (when (and enabled? (positive? range) (or (classic-theme?) hover? drag))
        (fill-rect dc 0 0 w h (T 'scroll-track)))
      (when (and enabled? (positive? range))
        (define-values (ts tl) (thumb))
        (define t (if (or hover? drag) (M 'scrollbar-thumb-hot) (M 'scrollbar-thumb)))
        (if vertical?
            (fill-rrect dc (- w t 3) (+ ts 2) t (max 0 (- tl 4)) (/ t 2) (T 'scroll-thumb))
            (fill-rrect dc (+ ts 2) (- h t 3) (max 0 (- tl 4)) t (/ t 2) (T 'scroll-thumb)))))

    ;; ---------------------------------------- input protocol

    (define/public (get-eventspace) (send owner get-eventspace))
    (define/public (skipping-enter-leave?) #f)
    (define/public (set-last-buttons l? m? r?) (void))
    (define/public (get-effective-cursor) #f)
    (define/public (get-default-cursor) 'arrow)
    (define/public (get-wheel-steps-mode) (send owner get-wheel-steps-mode))
    (define/public (deliver-key k) (send owner deliver-key k))
    (define/public (window-point-to-view rx ry)
      (send view from-root rx ry))

    (define/public (deliver-mouse m)
      (define p (if vertical? (send m get-y) (send m get-x)))
      (case (send m get-event-type)
        [(enter) (set! hover? #t) (send view set-needs-display)]
        [(leave) (set! hover? #f) (send view set-needs-display)]
        [(left-down)
         (when (and enabled? (positive? range) (send owner is-enabled-to-root?))
           (define-values (ts tl) (thumb))
           (cond
             [(< p ts) (set-pos (- pos page)) (on-change 'page-up)]
             [(> p (+ ts tl)) (set-pos (+ pos page)) (on-change 'page-down)]
             [else (set! drag (cons p pos)) (send view set-needs-display)]))]
        [(motion)
         (when drag
           (define-values (ts tl) (thumb))
           (define L (max 1 (- (len) (* 2 ARROW) tl)))
           (define new-pos (inexact->exact
                            (round (+ (cdr drag) (* (- p (car drag)) (/ range L))))))
           (unless (= new-pos pos)
             (set-pos new-pos)
             (on-change 'thumb)))]
        [(left-up)
         (when drag
           (set! drag #f)
           (send view set-needs-display))]
        [else (void)]))))
