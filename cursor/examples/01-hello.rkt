#lang racket

;; 教程 01：最小的 TUI 程序。
;; 运行：racket cursor/examples/01-hello.rkt

(require tui)

;; 所有交互示例都用 Esc 退出；第 5 章会详细解释 read-event。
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
   (put-at 7 5 "按 Esc 退出。")
   (wait-for-escape)))
