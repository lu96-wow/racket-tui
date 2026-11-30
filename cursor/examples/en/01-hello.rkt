#lang racket

(require tui)

;; All interactive examples exit with Esc; Chapter 5 explains read-event.
(define (wait-for-escape)
  (let loop ()
    (define ev (read-event))
    (unless (and (key-event? ev)
                 (eqv? (key-event-key ev) 'escape))
      (loop))))

(with-tui
 (λ ()
   (cursor-hide)
   (screen-clear)
   (put-at 3 5 "Hello, TUI!")
   (put-rgb-fg-at 5 5 255 128 0 "A terminal UI in Racket.")
   (put-at 7 5 "Press Esc to quit.")
   (wait-for-escape)))
