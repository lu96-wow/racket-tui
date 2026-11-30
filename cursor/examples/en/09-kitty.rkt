#lang racket

;; Tutorial 09: the optional advanced backend, tui/kitty.
;; Run: racket cursor/examples/en/09-kitty.rkt
;; Requires a terminal that supports the kitty keyboard protocol; falls back to ANSI otherwise.

(require tui/kitty
         racket/match)

(with-kitty
 (λ ()
   (cursor-hide)
   (screen-clear)
   (put-at 2 3 "Kitty keyboard demo: press any key; Esc quits.")
   (let loop ()
     (define ev (read-event))
     (match ev
       [(key-event key mods)
        (put-at 4 3
                (format "key=~s  type=~a  text=~s"
                        key
                        (key-event-type ev)
                        (key-event-text ev)))
        (unless (eqv? key 'escape)
          (loop))]
       [_ (loop)]))))
