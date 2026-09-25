#lang racket/base
;; Starts the host's event-loop integration once, when the platform loads.
(require racket/class
         "the-host.rkt")

(void (send the-host start!))
