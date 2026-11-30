#lang racket

(require tui)

;; Two registries: 256-color terminals use the first value, 16-color the second.
(style-define! 'app-title (color-fg* 45 6) attr-bold)
(style-define! 'app-muted (color-fg* 244 8))
(style-define! 'app-ok    (color-fg* 46 2) attr-bold)
(style-define! 'app-warn  (color-fg* 214 3) attr-bold)

(define (wait-for-escape)
  (let loop ()
    (define ev (read-event))
    (unless (and (key-event? ev)
                 (eqv? (key-event-key ev) 'escape))
      (loop))))

(define (draw)
  (define parts
    (list
     format-screen-clear
     (format-cursor-move 2 3)
     (format-styled 'app-title "Batch / Style demo")
     (format-cursor-move 4 3)
     (format-styled 'app-muted "format-* returns bytes; write the frame once.")
     (format-cursor-move 6 3)
     (format-styled 'app-ok "OK   ")
     (format-styled 'app-muted "connected")
     (format-cursor-move 7 3)
     (format-styled 'app-warn "WARN ")
     (format-styled 'app-muted "disk space low")
     (format-cursor-move 9 3)
     (format-content "style->bytes can be precomputed and cached:")
     (format-cursor-move 10 3)
     (style->bytes 'app-title)
     (format-content "precomputed title")
     (format-cursor-move 12 3)
     (format-content "Press Esc to quit.")
     format-reset))
  (put-bytes (apply bytes-append parts)))

(with-tui
 (λ ()
   (cursor-hide)
   (draw)
   (wait-for-escape)))
