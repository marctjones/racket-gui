#lang racket/base
;; list-box%: rows of cells in one or more columns, optional column headers,
;; a vertical scroll bar, and single / multiple / extended selection.
(require racket/class
         (only-in racket/list take drop)
         "local.rkt"
         "item.rkt"
         "view.rkt"
         "theme.rkt"
         "window.rkt"
         "scrollbar.rkt"
         "a11y.rkt"
         "../common/event.rkt"
         "../../syntax.rkt")

(provide (protect-out list-box%))

(define (remove-nth l i) (append (take l i) (drop l (add1 i))))
(define (replace l i v) (append (take l i) (list v) (drop l (add1 i))))

(define DCLICK-MSEC 500)

(defclass list-box% item%
  (init parent cb
        label kind x y w h
        choices style
        font label-font
        columns column-order)
  (inherit get-view get-control-font is-enabled-to-root? redraw register-as-child
           has-keyboard-focus? set-focus get-eventspace)

  (define cell-font (or font control-font))
  (define hdr-font (or label-font control-font))
  (define headers? (and (memq 'column-headers style) #t))
  (define can-click-column? (and (memq 'clickable-headers style) #t))
  (define allow-multi? (not (eq? kind 'single)))
  (define extended? (eq? kind 'extended))

  (define titles columns)
  (define itemss (cons choices
                       (for/list ([c (in-list (cdr columns))])
                         (for/list ([i choices]) ""))))
  (define widths (for/list ([c (in-list columns)]) #f)) ; #f = share remaining width
  (define min-widths (for/list ([c (in-list columns)]) 0))
  (define max-widths (for/list ([c (in-list columns)]) 10000))
  (define order (for/list ([i (in-range (length columns))]) i)) ; display position -> column
  (define data (map (lambda (x) (box #f)) choices))
  (define count (length choices))
  (define selected (make-hasheqv))
  (define anchor #f)
  (define top 0)       ; first visible row
  (define last-click #f) ; (cons row msec)

  (define-values (ctw cth ctd cta) (text-size "Xy" cell-font))
  ;; row padding beyond the text height (tokens.rkt `list-row-pad`, historically the
  ;; literal 8 here): 'compatible keeps rows the same height as before.
  (define row-h (+ (inexact->exact (ceiling cth)) (M 'list-row-pad)))
  (define hdr-h (if headers? (+ (inexact->exact (ceiling cth)) 10) 0))

  (define outer (make-item-view x y (max w 100) (max h (+ hdr-h (* 3 row-h) 4))))

  (super-new [parent parent]
             [view outer]
             [callback cb]
             [font font]
             [no-show? (memq 'deleted style)])

  (define scroller
    (new scroller%
         [owner this]
         [vertical? #t]
         [on-change (lambda (kind)
                      (set! top (send scroller get-pos))
                      (redraw))]))
  (send outer add-subview (send scroller get-view))

  (define/private (layout)
    (define w (send outer get-width))
    (define h (send outer get-height))
    (send (send scroller get-view) set-frame (- w SCROLL-WIDTH 1) (+ 1 hdr-h) SCROLL-WIDTH
          (max 0 (- h hdr-h 2)))
    (update-scroller))

  (define/private (update-scroller)
    (define vis (number-of-visible-items))
    (define range (max 0 (- count vis)))
    (set! top (max 0 (min top range)))
    (send scroller set-range range)
    (send scroller set-page vis)
    (send scroller set-pos top)
    (send (send scroller get-view) set-hidden (zero? range)))

  (define/override (set-size x y w h)
    (super set-size x y w h)
    (layout))

  (when column-order (set-column-order column-order))

  ;; ------------------------------------------------------------
  ;; drawing

  (define/private (content-width)
    (- (send outer get-width) 2 (if (zero? (send scroller get-range)) 0 SCROLL-WIDTH)))

  ;; x offset and width of each displayed column
  (define/private (column-spans)
    (define total (content-width))
    (define fixed (for/sum ([c (in-list order)]) (or (list-ref widths c) 0)))
    (define flex (for/sum ([c (in-list order)]) (if (list-ref widths c) 0 1)))
    (define share (if (zero? flex) 0 (max 20 (/ (- total fixed) flex))))
    (let loop ([cs order] [x 1] [acc null])
      (if (null? cs)
          (reverse acc)
          (let ([cw (or (list-ref widths (car cs)) share)])
            (loop (cdr cs) (+ x cw) (cons (list (car cs) x cw) acc))))))

  (define/override (draw-control dc w h)
    (define en (is-enabled-to-root?))
    (define rr (M 'radius-ctrl))
    (fill-rrect dc 0 0 w h rr (T (if en 'field 'ctrl-dis)))
    (define spans (column-spans))
    (when headers?
      (fill-rect dc 1 1 (- w 2) (- hdr-h 1) (T (if (classic-theme?) 'ctrl 'card-alt)))
      (draw-line dc 1 (- hdr-h 0.5) (- w 1) (- hdr-h 0.5) (T 'ctrl-border))
      (for ([sp (in-list spans)])
        (define-values (c cx cw) (apply values sp))
        (call-with-clip dc cx 0 (- cw 1) hdr-h
                        (lambda ()
                          (draw-text-in dc (list-ref titles c) (+ cx 8) (/ (- hdr-h cth) 2) (T 'text2) hdr-font)))
        (draw-line dc (+ cx cw -0.5) 4 (+ cx cw -0.5) (- hdr-h 4) (T 'ctrl-border))))
    (define vis (number-of-visible-items))
    (define cw (content-width))
    (for ([r (in-range top (min count (+ top vis)))])
      (define ry (+ hdr-h 1 (* (- r top) row-h)))
      (define sel? (hash-ref selected r #f))
      (when sel?
        (fill-rrect dc 3 ry (- cw 4) row-h (M 'radius-item) (T 'sel))
        (fill-rrect dc 3 (+ ry 6) 3 (- row-h 12) 1.5 (T (if en 'accent 'accent-dis))))
      (when (and (eqv? r anchor) (has-keyboard-focus?) allow-multi?)
        (stroke-rrect dc 3 ry (- cw 4) row-h (M 'radius-item) (T 'focus)))
      (for ([sp (in-list spans)])
        (define-values (c cx cwidth) (apply values sp))
        (define top-y (max (+ hdr-h 1) ry))
        (call-with-clip dc cx top-y (- cwidth 4) (- (min (+ ry row-h) (- h 1)) top-y)
                        (lambda ()
                          (draw-text-in dc (list-ref (list-ref itemss c) r) (+ cx 10) (+ ry (/ (- row-h cth) 2))
                                        (T (if en 'text 'text-dis)) cell-font)))))
    (stroke-rrect dc 0 0 w h rr (T (if (has-keyboard-focus?) 'accent 'ctrl-border))))

  ;; ------------------------------------------------------------
  ;; input

  (define/private (row-at m)
    (define y (send m get-y))
    (and (>= y hdr-h)
         (let ([r (+ top (quotient (- y hdr-h 1) row-h))])
           (and (< -1 r count) r))))

  (define/private (column-at m)
    (for/first ([sp (in-list (column-spans))]
                #:when (<= (cadr sp) (send m get-x) (+ (cadr sp) (caddr sp))))
      (car sp)))

  (define/private (notify type)
    (queue-window-event this (lambda () (clicked type))))

  (define/override (handle-mouse m)
    (super handle-mouse m)
    (case (send m get-event-type)
      [(left-down)
       (set-focus)
       (cond
         [(and headers? (< (send m get-y) hdr-h))
          (define c (column-at m))
          (when (and c can-click-column?)
            (queue-window-event this (lambda () (clicked-column c))))]
         [else
          (define r (row-at m))
          (when r
            (define now (send m get-time-stamp))
            (define dclick? (and last-click (= (car last-click) r)
                                 (< (- now (cdr last-click)) DCLICK-MSEC)))
            (set! last-click (if dclick? #f (cons r now)))
            (define changed?
              (cond
                [(not allow-multi?) (select-only r)]
                [(and extended? (send m get-shift-down) anchor)
                 (select-range anchor r (or (send m get-meta-down) (send m get-control-down)))]
                [(and extended? (not (or (send m get-meta-down) (send m get-control-down))))
                 (begin0 (select-only r) (set! anchor r))]
                [else ; multiple, or extended with cmd/ctl: toggle
                 (set! anchor r)
                 (if (hash-ref selected r #f) (hash-remove! selected r) (hash-set! selected r #t))
                 #t]))
            (redraw)
            (when changed? (notify 'list-box))
            (when dclick? (notify 'list-box-dclick)))])]
      [else (void)]))

  (define/private (select-only r)
    (define changed? (not (and (= (hash-count selected) 1) (hash-ref selected r #f))))
    (hash-clear! selected)
    (hash-set! selected r #t)
    (set! anchor r)
    changed?)

  (define/private (select-range a b keep?)
    (unless keep? (hash-clear! selected))
    (for ([i (in-range (min a b) (add1 (max a b)))])
      (hash-set! selected i #t))
    #t)

  (define/override (handle-key k)
    (define code (send k get-key-code))
    (define (go r)
      (define r* (max 0 (min (sub1 count) r)))
      (when (positive? count)
        (cond
          [(and extended? (send k get-shift-down) anchor)
           (select-range anchor r* #f)]
          [else (select-only r*)])
        (set! anchor r*)
        (scroll-into-view r*)
        (redraw)
        (notify 'list-box)))
    (define cur (or anchor (get-selection)))
    (case code
      [(up) (go (if (and cur (>= cur 0)) (sub1 cur) 0)) #t]
      [(down) (go (if (and cur (>= cur 0)) (add1 cur) 0)) #t]
      [(home) (go 0) #t]
      [(end) (go (sub1 count)) #t]
      [(prior) (go (- (or cur 0) (number-of-visible-items))) #t]
      [(next) (go (+ (or cur 0) (number-of-visible-items))) #t]
      [(wheel-up) (set-first-visible-item (- top 3)) #t]
      [(wheel-down) (set-first-visible-item (+ top 3)) #t]
      [(#\return) (when (and cur (>= cur 0)) (notify 'list-box-dclick)) #t]
      [else #f]))

  (define/private (scroll-into-view r)
    (define vis (number-of-visible-items))
    (cond
      [(< r top) (set-first-visible-item r)]
      [(>= r (+ top vis)) (set-first-visible-item (- r vis -1))]))

  ;; ------------------------------------------------------------
  ;; the list-box% protocol (see cocoa/list-box.rkt)

  (define/public (set-column-order column-order)
    (set! order column-order)
    (redraw))
  (define/public (get-column-order) order)
  (define/public (reset-column-order) (void))
  (define/public (set-column-label i s)
    (set! titles (replace titles i s))
    (redraw))
  (define/public (set-column-size i w min-w max-w)
    (set! widths (replace widths i w))
    (set! min-widths (replace min-widths i min-w))
    (set! max-widths (replace max-widths i max-w))
    (redraw))
  (define/public (get-column-size i)
    (define sp (for/first ([sp (in-list (column-spans))] #:when (= (car sp) i)) sp))
    (values (inexact->exact (round (if sp (caddr sp) 0)))
            (list-ref min-widths i)
            (list-ref max-widths i)))

  (define/public (get-label-font) hdr-font)
  (define/public (get-cell-font) cell-font)

  (define/public (get-selection)
    (if (zero? (hash-count selected))
        -1
        (apply min (hash-keys selected))))
  (define/public (get-selections)
    (sort (hash-keys selected) <))

  (define/public (number-of-visible-items)
    (max 1 (quotient (max 0 (- (send outer get-height) hdr-h 2)) row-h)))
  (define/public (get-first-item) top)
  (define/public (set-first-visible-item i)
    (define vis (number-of-visible-items))
    (set! top (max 0 (min i (- count vis))))
    (send scroller set-pos top)
    (redraw))

  (define/public (set-string i s [col 0])
    (set! itemss (replace itemss col (replace (list-ref itemss col) i s)))
    (reset))

  (define/public (number) count)
  (define/public (get-cell col n)
    (list-ref (list-ref itemss col) n))

  (define/public (append-column title)
    (set! titles (append titles (list title)))
    (set! itemss (append itemss (list (for/list ([i (in-list (car itemss))]) ""))))
    (set! widths (append widths (list #f)))
    (set! min-widths (append min-widths (list 0)))
    (set! max-widths (append max-widths (list 10000)))
    (set! order (append order (list (sub1 (length titles)))))
    (reset))

  (define/public (delete-column i)
    (set! titles (remove-nth titles i))
    (set! itemss (remove-nth itemss i))
    (set! widths (remove-nth widths i))
    (set! min-widths (remove-nth min-widths i))
    (set! max-widths (remove-nth max-widths i))
    (set! order (for/list ([c (in-list order)] #:unless (= c i)) (if (> c i) (sub1 c) c)))
    (reset))

  (define callback cb)
  (define/public (clicked event-type)
    (unless (zero? count)
      (callback this (new control-event%
                          [event-type event-type]
                          [time-stamp (current-milliseconds)]))))

  (define/public (clicked-column col)
    (when can-click-column?
      (callback this (new column-control-event%
                          [event-type 'list-box-column]
                          [time-stamp (current-milliseconds)]
                          [column col]))))

  (define/public (set-data i v) (set-box! (list-ref data i) v))
  (define/public (get-data i) (unbox (list-ref data i)))

  (define/public (selected? i) (hash-ref selected i #f))

  (define/public (select i [on? #t] [extend? #t])
    (when (< -1 i count)
      (if on?
          (begin
            (unless (and extend? allow-multi?) (hash-clear! selected))
            (hash-set! selected i #t)
            (set! anchor i))
          (hash-remove! selected i))
      (redraw)))
  (define/public (set-selection i)
    (select i #t #f))

  (define/private (shift-selection-after-delete i)
    (define old (hash-keys selected))
    (hash-clear! selected)
    (for ([r (in-list old)])
      (cond
        [(< r i) (hash-set! selected r #t)]
        [(> r i) (hash-set! selected (sub1 r) #t)]))
    (when (and anchor (>= anchor i)) (set! anchor (and (> anchor 0) (sub1 anchor)))))

  (define/public (delete i)
    (set! count (sub1 count))
    (set! itemss (for/list ([items (in-list itemss)])
                   (remove-nth items i)))
    (set! data (remove-nth data i))
    (shift-selection-after-delete i)
    (reset))
  (define/public (clear)
    (set! count 0)
    (set! itemss (for/list ([items (in-list itemss)]) null))
    (set! data null)
    (hash-clear! selected)
    (set! anchor #f)
    (reset))
  (define/public (set choices . more-choices)
    (set! itemss (cons choices
                       (let ([n (length choices)])
                         (for/list ([c (in-list (cdr itemss))]
                                    [i (in-naturals)])
                           (if (< i (length more-choices))
                               (list-ref more-choices i)
                               (for/list ([x (in-range n)]) ""))))))
    (set! data (map (lambda (x) (box #f)) choices))
    (set! count (length choices))
    (hash-clear! selected)
    (set! anchor #f)
    (reset))

  (public [append* append])
  (define (append* s [v #f])
    (set! count (add1 count))
    (set! itemss (cons (append (car itemss) (list s))
                       (for/list ([items (in-list (cdr itemss))])
                         (append items (list "")))))
    (set! data (append data (list (box v))))
    (reset))

  (define/public (reset)
    (update-scroller)
    (redraw))

  (define/override (maybe-register-as-child parent on?)
    (register-as-child parent on?))

  ;; minimal: role, label per row, bounds, selected/disabled/focused state,
  ;; and a press action that selects the row (racket-gui#41 basic scope)
  (define/override (get-a11y-node)
    (define v (get-view))
    (define-values (vx vy) (send v to-root 0 0))
    (define en (is-enabled-to-root?))
    (make-a11y-node
     #:role 'list-box #:view v #:label #f
     ;; note: `append` is shadowed inside this class (the list's own public
     ;; `append` method above), so build the state list without it
     #:state (filter values (list (and (not en) 'disabled) (and (has-keyboard-focus?) 'focused)))
     #:children
     (lambda ()
       (for/list ([i (in-range count)])
         (define ry (+ hdr-h 1 (* (- i top) row-h)))
         (make-a11y-node
          #:role 'list-item #:view #f
          #:label (get-cell 0 i)
          #:state (if (selected? i) '(selected) null)
          #:bounds (lambda () (values (+ vx 3) (+ vy ry) (max 0 (- (send v get-width) 6)) row-h))
          #:actions (if en (list (cons 'press (lambda () (select i #t #f) (clicked 'list-box)))) null))))))

  (layout))
