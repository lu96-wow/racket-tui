#lang racket

;; tui-exit 清理滚动区域时不应改变终端光标位置。
;; DECSTBM reset 本身会把光标归位到 (1,1)，所以退出序列必须用
;; DECSC/DECRC 把 reset 包起来。

(require rackunit
         racket/string
         "../base/tui.rkt")

(module+ test
  (test-case "tui-exit preserves cursor around scroll-region reset"
    (define out (open-output-string))
    (parameterize ([current-output-port out])
      (tui-exit))
    (check-true (string-contains? (get-output-string out)
                                  (string-append "\e7" "\e[r" "\e8")))))
