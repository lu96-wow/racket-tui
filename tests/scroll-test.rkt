#lang racket

;; 滚动实现的完整行为测试。
;;
;; 覆盖：
;;   1. format-* 产出的 ANSI 字节（含 0/非法区域规则）
;;   2. put/滚动包装层写出的字节 + tracked cursor 同步
;;   3. ANSI 解析器对 DECSTBM / SU / SD / IL / DL 的解释
;;   4. grid 原语的边界夹紧、区域外 no-op
;;   5. char 后端退出时恢复滚动区域
;;
;;   raco test tests/scroll-test.rkt

(require rackunit
         racket/string
         "../base/ansi/ansi-format.rkt"
         "../base/io/output.rkt"
         "../base/terminal/cursor-state.rkt"
         "../base-char/screen/grid.rkt"
         "../base-char/screen/ansi-parse.rkt"
         "../base-char/screen/render.rkt"
         (prefix-in c: "../char.rkt"))

;; ── 测试工具 ─────────────────────────────────────────────

(define (u s) (string->bytes/utf-8 s))

(define (capture-output thunk)
  (define out (open-output-string))
  (parameterize ([current-output-port out])
    (thunk)
    (get-output-string out)))

(define (parsed bs #:rows [rows 6] #:cols [cols 6])
  (define p (make-ansi-parser rows cols))
  (ansi-parser-feed-bytes! p bs)
  p)

(define (lines bs #:rows [rows 6] #:cols [cols 6])
  (grid->lines (ansi-parser-grid (parsed bs #:rows rows #:cols cols))
               #:trim-right? #f))

(define (cursor bs #:rows [rows 6] #:cols [cols 6])
  (call-with-values
   (λ () (grid-cursor (ansi-parser-grid (parsed bs #:rows rows #:cols cols))))
   list))

(define (region bs #:rows [rows 6] #:cols [cols 6])
  (define g (ansi-parser-grid (parsed bs #:rows rows #:cols cols)))
  (list (grid-scroll-top g) (grid-scroll-bottom g)))

;; 6 行 6 列，每行一个字母：A B C D E F
(define fill
  #"\e[2J\e[1;1HA\e[2;1HB\e[3;1HC\e[4;1HD\e[5;1HE\e[6;1HF")

(module+ test

  ;; ══════════════════════════════════════════════════════════
  ;; 1. format-* 字节
  ;; ══════════════════════════════════════════════════════════

  (test-case "format：DECSTBM / SU / SD / IL / DL 字节"
    (check-equal? (format-scroll-region 2 5) #"\e[2;5r" "DECSTBM")
    (check-equal? format-scroll-region-reset #"\e[r" "DECSTBM reset")
    (check-equal? (format-scroll-up 3) #"\e[3S" "SU")
    (check-equal? (format-scroll-down 3) #"\e[3T" "SD")
    (check-equal? (format-line-insert 3) #"\e[3L" "IL")
    (check-equal? (format-line-delete 3) #"\e[3M" "DL"))

  (test-case "format：0 / 非法区域规则"
    ;; 省略参数与 0 同义，按 1 处理
    (check-equal? (format-scroll-up 0) #"\e[1S")
    (check-equal? (format-scroll-down 0) #"\e[1T")
    (check-equal? (format-line-insert 0) #"\e[1L")
    (check-equal? (format-line-delete 0) #"\e[1M")
    ;; top >= bottom 退回全屏 reset
    (check-equal? (format-scroll-region 5 2) format-scroll-region-reset)
    (check-equal? (format-scroll-region 1 1) format-scroll-region-reset))

  ;; ══════════════════════════════════════════════════════════
  ;; 2. 输出包装层：字节 + tracked cursor
  ;; ══════════════════════════════════════════════════════════

  (test-case "输出包装层：DECSTBM 会归位 tracked cursor"
    (set-cursor! 9 9)
    (check-equal? (capture-output (λ () (scroll-region 2 5)))
                  "\e[2;5r")
    (check-equal? (call-with-values (λ () (get-cursor)) list) '(1 1))

    (set-cursor! 9 9)
    (check-equal? (capture-output scroll-region-reset) "\e[r")
    (check-equal? (call-with-values (λ () (get-cursor)) list) '(1 1)))

  (test-case "输出包装层：SU/SD/IL/DL 不移动 tracked cursor"
    (set-cursor! 4 3)
    (check-equal? (capture-output
                   (λ ()
                     (scroll-up 1)
                     (scroll-down 2)
                     (line-insert 3)
                     (line-delete 4)))
                  (string-append "\e[1S" "\e[2T" "\e[3L" "\e[4M"))
    (check-equal? (call-with-values (λ () (get-cursor)) list) '(4 3)))

  ;; ══════════════════════════════════════════════════════════
  ;; 3. ANSI 解析：DECSTBM / 光标归位 / 区域 reset
  ;; ══════════════════════════════════════════════════════════

  (test-case "解析：DECSTBM 设置区域并归位"
    (check-equal? (region (bytes-append fill #"\e[2;5r")) '(1 4))
    (check-equal? (cursor (bytes-append fill #"\e[1;1H\e[3;3H\e[2;5r"))
                  '(0 0) "DECSTBM 归位")
    ;; 省略 top / bottom 与 0 都按默认值处理
    (check-equal? (region (bytes-append fill #"\e[2;r")) '(1 5) "省略 bottom")
    (check-equal? (region (bytes-append fill #"\e[0;0r")) '(0 5) "0 参数")
    (check-equal? (cursor (bytes-append fill #"\e[0;0r")) '(0 0)))

  (test-case "解析：重新进入备用屏时滚动区域复位"
    ;; 上一次 alt 会话设置的 2..5 不能泄漏到下一次 alt 会话
    (check-equal? (region #"\e[?1049h\e[2;5r\e[?1049l\e[?1049h")
                  '(0 5)
                  "重新 enable alt 后应为全屏区域")
    ;; 主屏区域也不受 alt 会话影响
    (check-equal? (region #"\e[2;5r\e[?1049h\e[?1049l")
                  '(1 4)
                  "退出 alt 后主屏区域保持"))

  (test-case "解析：CSI r 恢复全屏区域"
    (check-equal? (region (bytes-append fill #"\e[2;5r\e[r")) '(0 5))
    (check-equal? (region (bytes-append fill #"\e[2;5r\e[0;0r")) '(0 5))
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[r\e[1S"))
                  '("B     " "C     " "D     " "E     " "F     " "      ")))

  ;; ══════════════════════════════════════════════════════════
  ;; 4. SU / SD
  ;; ══════════════════════════════════════════════════════════

  (test-case "解析：SU 只滚区域内"
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[2S"))
                  '("A     " "D     " "E     " "      " "      " "F     "))
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[0S"))
                  '("A     " "C     " "D     " "E     " "      " "F     ")
                  "0 按 1")
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[99S"))
                  '("A     " "      " "      " "      " "      " "F     ")
                  "n 超过区域高度 → 清空区域"))

  (test-case "解析：SD 只滚区域内"
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[1T"))
                  '("A     " "      " "B     " "C     " "D     " "F     "))
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[99T"))
                  '("A     " "      " "      " "      " "      " "F     ")
                  "n 超过区域高度 → 清空区域"))

  ;; ══════════════════════════════════════════════════════════
  ;; 5. IL / DL
  ;; ══════════════════════════════════════════════════════════

  (test-case "解析：IL / DL 在光标行生效且不移动光标"
    (define il (bytes-append fill #"\e[2;5r\e[3;1H\e[1L"))
    (check-equal? (lines il)
                  '("A     " "B     " "      " "C     " "D     " "F     "))
    (check-equal? (cursor il) '(2 0) "IL 不动光标")

    (define dl (bytes-append fill #"\e[2;5r\e[3;1H\e[1M"))
    (check-equal? (lines dl)
                  '("A     " "B     " "D     " "E     " "      " "F     "))
    (check-equal? (cursor dl) '(2 0) "DL 不动光标")

    ;; n 超过剩余行数时夹到区域底部
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[3;1H\e[99L"))
                  '("A     " "B     " "      " "      " "      " "F     "))
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[3;1H\e[99M"))
                  '("A     " "B     " "      " "      " "      " "F     ")))

  (test-case "解析：光标在区域外时 IL / DL 是 no-op"
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[1;1H\e[1L"))
                  '("A     " "B     " "C     " "D     " "E     " "F     "))
    (check-equal? (lines (bytes-append fill #"\e[2;5r\e[6;1H\e[1M"))
                  '("A     " "B     " "C     " "D     " "E     " "F     ")))

  ;; ══════════════════════════════════════════════════════════
  ;; 6. grid 原语边界
  ;; ══════════════════════════════════════════════════════════

  (test-case "grid：区域夹紧 / 非法区域 / n 夹紧"
    (define g (make-grid 6 4))
    (grid-set-scroll-region! g 1 4)
    (check-equal? (list (grid-scroll-top g) (grid-scroll-bottom g)) '(1 4))
    (grid-set-scroll-region! g 4 2)
    (check-equal? (list (grid-scroll-top g) (grid-scroll-bottom g)) '(0 5)
                  "非法区域 → 全屏")
    (grid-scroll-up! g 99)
    (check-true (for/and ([r (in-range 6)] [c (in-range 4)])
                  (cell-default? (grid-ref g r c)))
                "SU 99 清空全屏且不越界")
    (grid-scroll-down! g 99)
    (check-true (for/and ([r (in-range 6)] [c (in-range 4)])
                  (cell-default? (grid-ref g r c)))
                "SD 99 清空全屏且不越界"))

  (test-case "grid：IL / DL 区域外 no-op"
    (define g (make-grid 6 4))
    (grid-set-scroll-region! g 1 4)
    (grid-move! g 0 0)
    (grid-insert-lines! g 1)
    (grid-delete-lines! g 1)
    (check-true (for/and ([r (in-range 6)] [c (in-range 4)])
                  (cell-default? (grid-ref g r c)))
                "区域外 IL/DL 不改变内容"))

  ;; ══════════════════════════════════════════════════════════
  ;; 7. char 生命周期
  ;; ══════════════════════════════════════════════════════════

  (test-case "char 退出时恢复滚动区域"
    (parameterize ([c:current-screen-size (cons 6 8)])
      (c:with-tui (λ () (c:scroll-region 2 5)))
      (check-equal? (c:grid-scroll-top (c:the-screen)) 0)
      (check-equal? (c:grid-scroll-bottom (c:the-screen)) 5))))
