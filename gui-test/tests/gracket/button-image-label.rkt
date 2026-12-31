#lang racket/gui
(require rackunit
         ffi/unsafe)

;; Check the label of a button with both an image and text on Linux

(define (gtk name type)
  (get-ffi-obj name (ffi-lib "libgtk-3" '("0")) type))

(when (eq? (system-type) 'unix)
  (define f (new frame% [label "Buttons"]))
  (define (gtk-label label)
    (define b (new button% [parent f] [label label]))
    ((gtk "gtk_button_get_label" (_fun _pointer -> _string/utf-8)) (send b get-client-handle)))
  (define bm (make-bitmap 10 10))
  (for ([label '("a_b &Save" "x && y" "plain")]
        [expected '("a__b _Save" "x & y" "plain")])
    (check-equal? (gtk-label label) expected)
    (for ([where '(left right top bottom)])
      (check-equal? (gtk-label (list bm label where)) expected))))
