#lang racket

;; Tutorial 08: preview one frame with tui/char, without a terminal.
;; Run: racket cursor/examples/en/08-char-preview.rkt

(require tui/char)

(parameterize ([current-screen-size (cons 8 40)])
  (with-tui
   (λ ()
     (put-at 2 3 "Hello from tui/char")
     (put-rgb-fg-at 4 3 80 200 255 "No TTY needed.")
     (displayln (char-frame)))))
