#lang racket

;; 教程 09：可选的高级后端 tui/kitty。
;; 运行：racket cursor/examples/09-kitty.rkt
;; 需要支持 kitty keyboard protocol 的终端；不支持时会回退到 ANSI。

(require tui/kitty
         racket/match)

(with-kitty
 (λ ()
   (cursor-hide)
   (screen-clear)
   (put-at 2 3 "Kitty keyboard demo：按任意键，Esc 退出。")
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
