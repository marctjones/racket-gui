#lang racket
;; a 2htdp/universe big-bang program: a red circle that grows; key "r" resets
(require 2htdp/universe 2htdp/image)
(define (draw n) (place-image (circle (+ 10 n) "solid" "red") 100 100 (empty-scene 200 200)))
(big-bang 0
  [on-tick add1 0.05]
  [to-draw draw]
  [on-key (lambda (n k) (if (key=? k "r") 0 n))]
  [stop-when (lambda (n) (> n 80))])
