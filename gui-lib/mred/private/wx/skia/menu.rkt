#lang racket/base
;; Menus: menu-bar%, menu% and menu-item% keep the menu data (as the
;; platform-independent layer expects, see cocoa/menu*.rkt); menus are shown
;; as in-window popups (popup.rkt), and a frame's menu bar is drawn at the top
;; of the frame (frame.rkt). Keyboard shortcuts are handled by mred's keymaps
;; (wxmenu.rkt), so only the shortcut text is shown here.
(require racket/class
         (only-in racket/list take drop)
         racket/draw
         "local.rkt"
         "view.rkt"
         "theme.rkt"
         "host.rkt"
         "window.rkt"
         "popup.rkt"
         "../common/event.rkt"
         "../common/queue.rkt"
         "../../syntax.rkt"
         "../../lock.rkt")

(provide (protect-out menu%
                      menu-item%
                      menu-bar%))

(define BAR-H 30)
(define MI-H 28)
(define SEP-H 9)
(define MPAD 4)

(struct mitem (item checkable?))

(define (clean-label s)
  (regexp-replace* #rx"&(.)" (regexp-replace #rx"\t.*$" s "") "\\1"))

;; "\tCut=<flags><code>" (see mrmenu.rkt) -> display string, or #f
(define (shortcut-text label)
  (define m (regexp-match #rx"\tCut=(.)(.*)$" label))
  (define m2 (and (not m) (regexp-match #rx"\t(.+)$" label)))
  (cond
    [m
     (define flags (- (char->integer (string-ref (cadr m) 0)) (char->integer #\A)))
     (define code (caddr m))
     (define key (let ([n (string->number code)])
                   (if n
                       (let ([c (integer->char n)])
                         (case c
                           [(#\return) "↩"] [(#\tab) "⇥"] [(#\space) "Space"]
                           [(#\backspace) "⌫"] [(#\rubout) "⌦"]
                           [else (string (char-upcase c))]))
                       (string-upcase code))))
     (string-append (if (positive? (bitwise-and flags 4)) "⌃" "")
                    (if (positive? (bitwise-and flags 2)) "⌥" "")
                    (if (positive? (bitwise-and flags 1)) "⇧" "")
                    (if (positive? (bitwise-and flags 8)) "" "⌘")
                    key)]
    [m2 (cadr m2)]
    [else #f]))

;; ------------------------------------------------------------
;; menu-item%

(defclass menu-item% object%
  (define/public (id) this)

  (define parent #f)
  (define/public (selected)
    (send parent item-selected this))
  (define/public (selected-checkable)
    (set! checked? (not checked?))
    (send parent item-selected this))

  (define/public (set-parent p)
    (set! parent p))

  (define label #f)
  (define/public (set-label l) (set! label l))
  (define/public (get-label) label)

  (define checked? #f)
  (define/public (set-checked c?) (set! checked? c?))
  (define/public (get-checked) checked?)

  (define enabled? #t)
  (define/public (set-enabled-flag e?) (set! enabled? e?))
  (define/public (get-enabled-flag) enabled?)

  (define submenu #f)
  (define/public (set-submenu m) (set! submenu m))
  (define/public (get-submenu) submenu)

  (super-new))

;; ------------------------------------------------------------
;; menu%

(defclass menu% object%
  (init-field label
              callback
              font)

  (super-new)

  (define items null) ; list of mitem or #f (separator)
  (define/public (get-mitems) items)

  (define parent #f)
  (define/public (set-parent p) (set! parent p))
  (define/public (get-parent-menu) parent)
  (define/public (get-top-parent)
    (and parent
         (if (parent . is-a? . menu%)
             (send parent get-top-parent)
             (send parent get-top-window))))

  ;; set while this menu is shown by `do-popup`
  (define popup-box #f)

  (define/public (item-selected menu-item)
    ;; called in the eventspace thread
    (cond
      [popup-box (set-box! popup-box menu-item)]
      [(parent . is-a? . menu%)
       (send parent item-selected menu-item)]
      [else
       (let ([top (get-top-parent)])
         (when top
           (queue-window-event
            top
            (lambda () (send top on-menu-command menu-item)))))]))

  ;; wx: the window% whose popup-menu was called; x, y: root coordinates
  (define/public (do-popup wx x y queue-cb)
    (define surface (send wx get-surface))
    (when (and surface (pair? items))
      (define b (box #f))
      (set! popup-box b)
      (open-menu-popup surface this x y
                       #:on-close
                       (lambda ()
                         (set! popup-box #f)
                         (let* ([i (unbox b)]
                                [e (new popup-event% [event-type 'menu-popdown])])
                           (send e set-menu-id i)
                           (queue-cb (lambda () (callback this e))))))))

  (public [append-item append])
  (define (append-item i label help-str-or-submenu chckable?)
    (send i set-label label)
    (when (help-str-or-submenu . is-a? . menu%)
      (send i set-submenu help-str-or-submenu)
      (send help-str-or-submenu set-parent this))
    (set! items (append items (list (mitem i chckable?))))
    (send i set-parent this))

  (define/public (append-separator)
    (set! items (append items (list #f))))

  (define/public (select mb) #f)
  (define/public (get-font) font)
  (define/public (set-width w) (void))
  (define/public (set-title s) (set! label s))
  (define/public (set-help-string m s) (void))
  (define/public (number) (length items))

  (define/private (find-pos item)
    (for/or ([i (in-list items)]
             [pos (in-naturals)])
      (and i
           (eq? (mitem-item i) item)
           pos)))

  (define/public (set-label item label)
    (when (find-pos item)
      (send item set-label label)))

  (define/public (check item on?)
    (when (find-pos item)
      (send item set-checked (and on? #t))))

  (define/public (enable item on?)
    (when (find-pos item)
      (send item set-enabled-flag (and on? #t))))

  (define/public (checked? item)
    (send item get-checked))

  (define/public (delete-by-position pos)
    (when (< -1 pos (length items))
      (set! items (append (take items pos)
                          (drop items (add1 pos))))))

  (define/public (delete item)
    (let ([pos (find-pos item)])
      (when pos
        (delete-by-position pos)))))

;; ------------------------------------------------------------
;; menu popups

(define menu-popup%
  (class popup%
    (init-field menu
                [parent-popup #f]
                [bar #f]              ; the menu-bar% that opened this one, if any
                [on-closed void])
    (inherit-field view surface)
    (inherit close open inner-to-root inner-width)
    (super-new)

    (define hot #f)          ; index into rows
    (define child #f)        ; open submenu popup
    (define armed? #f)
    (define chosen #f)       ; (cons menu-item mitem) when an item is picked

    (define rows (send menu get-mitems))

    (define/private (row-y i)
      (+ MPAD (for/sum ([r (in-list (take rows i))]) (if r MI-H SEP-H))))
    (define/public (height)
      (+ (* 2 MPAD) (for/sum ([r (in-list rows)]) (if r MI-H SEP-H))))
    (define/public (width)
      (+ 16
         (for/fold ([m 120]) ([r (in-list rows)] #:when r)
           (define lbl (send (mitem-item r) get-label))
           (define-values (tw th td ta) (text-size (clean-label lbl)))
           (define sc (shortcut-text lbl))
           (define-values (sw sh sd sa) (if sc (text-size sc) (values 0 0 0 0)))
           (max m (+ 32 tw (if sc (+ 32 sw) 0) 24)))))

    (define/private (item-enabled? r)
      (and r (send (mitem-item r) get-enabled-flag)))

    (define/override (draw dc w h)
      (super draw dc w h)
      (for ([r (in-list rows)]
            [i (in-naturals)])
        (define y (row-y i))
        (cond
          [(not r)
           (draw-line dc 8 (+ y (/ SEP-H 2)) (- w 8) (+ y (/ SEP-H 2)) (T 'menu-border))]
          [else
           (define it (mitem-item r))
           (define en (item-enabled? r))
           (when (and (eqv? i hot) en)
             (fill-rrect dc 4 y (- w 8) MI-H (M 'radius-item) (T 'sub-hover)))
           (define lbl (send it get-label))
           (define fg (T (if en 'text 'text-dis)))
           (define-values (tw th td ta) (text-size "Xy"))
           (define ty (+ y (/ (- MI-H th) 2)))
           (when (send it get-checked)
             (draw-check-mark dc 8 (+ y 6) 16 fg))
           (draw-text-in dc (clean-label lbl) 30 ty fg)
           (define sc (shortcut-text lbl))
           (when sc
             (define-values (sw sh sd sa) (text-size sc))
             (draw-text-in dc sc (- w 14 sw) ty (T 'text2)))
           (when (send it get-submenu)
             (draw-chevron dc (- w 14) (+ y (/ MI-H 2)) 8 fg 'right))])))

    (define/private (index-at y)
      (for/first ([r (in-list rows)]
                  [i (in-naturals)]
                  #:when (let ([ry (row-y i)])
                           (and (>= y ry) (< y (+ ry (if r MI-H SEP-H))))))
        i))

    (define/private (set-hot! i)
      (unless (eqv? i hot)
        (set! hot i)
        (send view set-needs-display)
        ;; open or close submenus to follow the hot item
        (when child
          (unless (and i (let ([r (list-ref rows i)])
                           (and r (eq? (send (mitem-item r) get-submenu) (get-field menu child)))))
            (send child close-self)
            (set! child #f)))
        (when (and i (not child))
          (define r (list-ref rows i))
          (when (and (item-enabled? r) (send (mitem-item r) get-submenu))
            (open-child i)))))

    (define/private (open-child i)
      (define r (list-ref rows i))
      (define sub (send (mitem-item r) get-submenu))
      (define-values (ox oy) (inner-to-root))
      (define p (new menu-popup% [surface surface] [menu sub] [parent-popup this] [bar bar]))
      (set! child p)
      (send p open (+ ox (inner-width) -4) (+ oy (row-y i) (- MPAD))
            (send p width) (send p height)))

    (define/public (close-self)
      (when child (send child close-self) (set! child #f))
      (close))

    ;; close this popup and every parent
    (define/public (close-all)
      (close-self)
      (if parent-popup
          (send parent-popup close-all)
          (finish)))

    (define/private (finish)
      (on-closed chosen))

    (define/private (choose i)
      (define r (list-ref rows i))
      (when (and (item-enabled? r) (not (send (mitem-item r) get-submenu)))
        (define it (mitem-item r))
        (root-popup-chose (cons it r))
        (close-all)))

    (define/public (root-popup-chose c)
      (if parent-popup
          (send parent-popup root-popup-chose c)
          (set! chosen c)))

    (define/override (mouse-inside kind x y e)
      (case kind
        [(mouse-move mouse-down)
         (when (eq? kind 'mouse-down) (set! armed? #t))
         (define i (index-at y))
         (unless (eqv? i hot) (set! armed? #t))
         (set-hot! (and i (list-ref rows i) i))]
        [(mouse-up)
         (define i (index-at y))
         (when (and i armed? (list-ref rows i))
           (choose i))]
        [else (void)]))

    (define/override (mouse-outside kind e)
      (cond
        [parent-popup
         ;; let the parent menu track the pointer
         (send parent-popup handle-mouse e)]
        [(and bar (send bar bar-handles-mouse? kind e this)) (void)]
        [(eq? kind 'mouse-down) (close-all)]
        [(eq? kind 'mouse-up) (when armed? (close-all))]
        [else (when (and hot (not child)) (set-hot! #f))]))

    (define/override (handle-key k)
      (define code (send k get-key-code))
      (define n (length rows))
      (define (step d)
        (let loop ([i (if hot (+ hot d) (if (positive? d) 0 (sub1 n)))] [tries n])
          (cond
            [(zero? tries) (void)]
            [(< i 0) (loop (sub1 n) (sub1 tries))]
            [(>= i n) (loop 0 (sub1 tries))]
            [(item-enabled? (list-ref rows i))
             (set! hot i)
             (send view set-needs-display)]
            [else (loop (+ i d) (sub1 tries))])))
      (case code
        [(escape) (if parent-popup
                      (begin (close-self) (send parent-popup child-closed))
                      (close-all))]
        [(up) (step -1)]
        [(down) (step 1)]
        [(right)
         (cond
           [(and hot (let ([r (list-ref rows hot)])
                       (and (item-enabled? r) (send (mitem-item r) get-submenu))))
            (unless child (open-child hot))]
           [bar (send bar move-menu this 1)])]
        [(left)
         (cond
           [parent-popup (close-self) (send parent-popup child-closed)]
           [bar (send bar move-menu this -1)])]
        [(#\return #\space #\u3)
         (when hot
           (define r (list-ref rows hot))
           (if (and (item-enabled? r) (send (mitem-item r) get-submenu))
               (open-child hot)
               (choose hot)))]
        [else (void)]))

    (define/public (child-closed)
      (set! child #f))))

;; x, y: root coordinates
(define (open-menu-popup surface menu x y
                         #:bar [bar #f]
                         #:on-close [on-close void])
  (define p (new menu-popup% [surface surface] [menu menu] [bar bar]
                 [on-closed (lambda (chosen)
                              (when chosen
                                (define it (car chosen))
                                (if (mitem-checkable? (cdr chosen))
                                    (send it selected-checkable)
                                    (send it selected)))
                              (on-close))]))
  (send p open x y (send p width) (send p height))
  p)

;; ------------------------------------------------------------
;; menu-bar%

(defclass menu-bar% object%
  (define menus null) ; list of (list* menu title enabled-box)

  (define top-wx #f)
  (define/public (set-top-window top)
    (set! top-wx top))
  (define/public (get-top-window)
    top-wx)

  (define bar-view (new view% [draw-proc (lambda (dc w h) (draw dc w h))]))
  (send bar-view set-wx this)
  (define/public (get-bar-view) bar-view)
  (define/public (has-items?) (pair? menus))
  (define/public (get-bar-height) BAR-H)
  (define/public (set-bar-frame x y w h)
    (send bar-view set-frame x y w h))

  (define open-index #f)
  (define open-popup #f)
  (define hot #f)

  (define/private (changed)
    (when top-wx (send top-wx menu-bar-changed))
    (send bar-view set-needs-display))

  (define/public (enable-top pos on?)
    (set-box! (cddr (list-ref menus pos)) on?)
    (send bar-view set-needs-display))

  (define/public (delete which pos)
    (set! menus (append (take menus pos) (drop menus (add1 pos))))
    (changed))

  (public [append-menu append])
  (define (append-menu menu title)
    (set! menus (append menus (list (list* menu title (box #t)))))
    (send menu set-parent this)
    (changed))

  (define/public (install) (void))

  (define/public (set-label-top pos str)
    (set! menus (append
                 (take menus pos)
                 (let ([i (list-ref menus pos)])
                   (list (cons (car i) (cons str (cddr i)))))
                 (drop menus (add1 pos))))
    (send bar-view set-needs-display))

  (define/public (do-on-menu-click)
    (when top-wx (send top-wx on-menu-click)))

  ;; ---------------------------------------- drawing

  (define/private (spans)
    (let loop ([ms menus] [x 4] [acc null])
      (if (null? ms)
          (reverse acc)
          (let-values ([(tw th td ta) (text-size (clean-label (cadr (car ms))))])
            (define w (+ tw 20))
            (loop (cdr ms) (+ x w) (cons (list x w) acc))))))

  (define/private (draw dc w h)
    (fill-rect dc 0 0 w h (T 'bg))
    (draw-line dc 0 (- h 0.5) w (- h 0.5) (T 'card-border))
    (for ([m (in-list menus)]
          [sp (in-list (spans))]
          [i (in-naturals)])
      (define en (unbox (cddr m)))
      (when (or (eqv? i open-index) (and (eqv? i hot) en))
        (fill-rrect dc (car sp) 3 (cadr sp) (- h 6) (M 'radius-item)
                    (T (if (eqv? i open-index) 'sub-press 'sub-hover))))
      (define-values (tw th td ta) (text-size "Xy"))
      (draw-text-in dc (clean-label (cadr m)) (+ (car sp) 10) (/ (- h th) 2)
                    (T (if en 'text 'text-dis)))))

  ;; ---------------------------------------- input (as a view target)

  (define/public (get-eventspace) (send top-wx get-eventspace))
  (define/public (skipping-enter-leave?) #f)
  (define/public (set-last-buttons l? m? r?) (void))
  (define/public (get-effective-cursor) #f)
  (define/public (get-default-cursor) 'arrow)
  (define/public (get-wheel-steps-mode) 'one)
  (define/public (deliver-key k) (send top-wx deliver-key k))
  (define/public (window-point-to-view rx ry) (send bar-view from-root rx ry))

  (define/private (index-at-root rx ry)
    (define-values (x y) (send bar-view from-root rx ry))
    (and (<= 0 y (send bar-view get-height))
         (for/first ([sp (in-list (spans))]
                     [i (in-naturals)]
                     #:when (<= (car sp) x (+ (car sp) (cadr sp))))
           i)))

  (define/public (deliver-mouse m)
    (define x (send m get-x))
    (define-values (rx ry) (send bar-view to-root x (send m get-y)))
    (case (send m get-event-type)
      [(enter motion)
       (define i (index-at-root rx ry))
       (unless (eqv? i hot) (set! hot i) (send bar-view set-needs-display))]
      [(leave) (set! hot #f) (send bar-view set-needs-display)]
      [(left-down)
       (define i (index-at-root rx ry))
       (when i (open-menu i))]
      [else (void)]))

  (define/public (open-menu i)
    (define m (list-ref menus i))
    (when (unbox (cddr m))
      ;; let the program update its menus (on-demand), as on click in a native menu bar
      (send top-wx on-menu-click)
      (define sp (list-ref (spans) i))
      (define-values (ox oy) (send bar-view to-root (car sp) (send bar-view get-height)))
      (set! open-index i)
      (send bar-view set-needs-display)
      (set! open-popup
            (open-menu-popup (send top-wx get-surface) (car m) ox oy
                             #:bar this
                             #:on-close (lambda ()
                                          (set! open-index #f)
                                          (set! open-popup #f)
                                          (send bar-view set-needs-display))))))

  ;; called by an open menu's popup for pointer input outside the popup;
  ;; returns #t if handled (moving to another menu of the bar)
  (define/public (bar-handles-mouse? kind e popup)
    (define i (index-at-root (hevent-x e) (hevent-y e)))
    (cond
      [(not i) #f]
      [(eqv? i open-index)
       ;; pressing the open menu's title again closes it
       (when (eq? kind 'mouse-down) (send popup close-all))
       #t]
      [(memq kind '(mouse-move mouse-down))
       (when (unbox (cddr (list-ref menus i)))
         (send popup close-all)
         (open-menu i))
       #t]
      [else #t]))

  (define/public (move-menu popup d)
    (define n (length menus))
    (when (and open-index (> n 1))
      (define i (modulo (+ open-index d) n))
      (send popup close-all)
      (open-menu i)))

  (super-new))
