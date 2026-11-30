#lang racket

;; 教程 08：用 tui/char 在没有终端的环境里预览一帧。
;; 运行：racket cursor/examples/08-char-preview.rkt

(require tui/char)

(parameterize ([current-screen-size (cons 8 40)])
  (with-tui
   (λ ()
     (put-at 2 3 "Hello from tui/char")
     (put-rgb-fg-at 4 3 80 200 255 "No TTY needed.")
     (displayln (char-frame)))))
