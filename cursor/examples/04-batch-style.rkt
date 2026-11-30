#lang racket

;; 教程 04：format-* 批量输出 + 命名样式。
;; 运行：racket cursor/examples/04-batch-style.rkt

(require tui)

;; 双 registry：256 色终端用第一个值，16 色终端用第二个值。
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
     (format-styled 'app-muted "format-* 返回字节；拼好后一次写出。")
     (format-cursor-move 6 3)
     (format-styled 'app-ok "OK   ")
     (format-styled 'app-muted "已连接")
     (format-cursor-move 7 3)
     (format-styled 'app-warn "WARN ")
     (format-styled 'app-muted "磁盘空间不足")
     (format-cursor-move 9 3)
     (format-content "style->bytes 可以预先计算并缓存：")
     (format-cursor-move 10 3)
     (style->bytes 'app-title)
     (format-content "预计算的标题")
     (format-cursor-move 12 3)
     (format-content "按 Esc 退出。")
     format-reset))
  (put-bytes (apply bytes-append parts)))

(with-tui
 (λ ()
   (cursor-hide)
   (draw)
   (wait-for-escape)))
