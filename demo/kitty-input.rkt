#lang racket

;; kitty 键盘协议调试器（raw / event / callback 三层）
;;
;;   racket demo/kitty-input.rkt
;;
;; 与 demo/input.rkt 对齐，但额外显示 kitty 的：
;;   · event-type: press / repeat / release
;;   · Super / Hyper / Meta / CapsLock / NumLock
;;   · associated text、shifted key、base layout key
;;
;; 滚动：
;;   ↑/↓           上下滚 1 行
;;   PgUp/PgDn     上下滚一屏
;;   Home/End      跳到日志顶部/底部
;;   鼠标滚轮      上下滚
;;   Ctrl/Alt+方向键 不会被当成滚动，而是记录为输入事件
;;
;; q 或 Ctrl+Q 退出。

(require "../kitty.rkt"
         racket/list
         racket/string)

;; ── 终端尺寸 / 日志视口 ─────────────────────────────────

(define-values (r0 c0) (get-window-size))
(define rows (max 4 (if (and r0 (positive? r0)) r0 24)))
(define cols (max 20 (if (and c0 (positive? c0)) c0 80)))

(define header-h 2)
(define status-h 1)
(define (view-h) (max 1 (- rows header-h status-h)))

(define lines '())       ; 日志行，oldest -> newest
(define scroll 0)        ; 0 = 跟随末尾；>0 = 往回看多少行
(define count 0)
(define running? #t)

(define (clamp v lo hi) (max lo (min hi v)))

(define (truncate-line s)
  (if (> (string-length s) cols)
      (substring s 0 cols)
      s))

(define (scroll-max)
  (max 0 (- (length lines) (view-h))))

(define (scroll-by! n)
  (set! scroll (clamp (+ scroll n) 0 (scroll-max)))
  (draw!))

(define (scroll-home!)
  (set! scroll (scroll-max))
  (draw!))

(define (scroll-end!)
  (set! scroll 0)
  (draw!))

(define (draw!)
  (screen-clear)
  (put-at 1 1 (truncate-line
               (format "kitty input debug   events=~a  lines=~a  view=~ax~a"
                       count (length lines) rows cols)))
  (put-at 2 1 (truncate-line
               "↑↓ PgUp/PgDn Home/End: scroll · wheel: scroll · q/Ctrl+Q: quit · Ctrl/Alt+arrow: log"))
  (define v (list->vector lines))
  (define total (vector-length v))
  (define max-off (max 0 (- total (view-h))))
  (set! scroll (min scroll max-off))
  (define start (max 0 (- total (view-h) scroll)))
  (for ([i (in-range (view-h))])
    (define idx (+ start i))
    (when (< idx total)
      (put-at (+ header-h 1 i) 1 (truncate-line (vector-ref v idx)))))
  (define status
    (format "scroll ~a/~a  view ~a lines  events ~a  [End = tail]"
            scroll max-off (view-h) count))
  (put-at rows 1 (truncate-line status))
  (flush!))

(define (append-log! block)
  (set! lines (append lines block))
  (draw!))

;; ── 修饰键 / 按键描述 ───────────────────────────────────

(define (fmt-mods m)
  (define triple
    (cond
      [(mods? m) (list (mods-ctrl? m) (mods-alt? m) (mods-shift? m))]
      [(and (list? m) (>= (length m) 3)) (take m 3)]
      [else '(#f #f #f)]))
  (define parts
    (filter values
            (list (and (list-ref triple 0) "Ctrl")
                  (and (list-ref triple 1) "Alt")
                  (and (list-ref triple 2) "Shift")
                  (and (mods-super? m) "Super")
                  (and (mods-hyper? m) "Hyper")
                  (and (mods-meta? m) "Meta")
                  (and (mods-caps-lock? m) "CapsLock")
                  (and (mods-num-lock? m) "NumLock"))))
  (if (null? parts) "无" (string-join parts "+")))

;; 只把会改变语义的修饰键算作“非普通”：Caps/Num Lock 不阻止滚动快捷键。
(define (plain-mods? m)
  (and (mods? m)
       (not (mods-ctrl? m))
       (not (mods-alt? m))
       (not (mods-shift? m))
       (not (or (mods-super? m)
                (mods-hyper? m)
                (mods-meta? m)))))

(define (hex4 n)
  (define s (string-upcase (number->string n 16)))
  (string-append (make-string (max 0 (- 4 (string-length s))) #\0) s))

(define (describe-key k)
  (cond
    [(char? k)
     (format "~s (U+~a)" k (hex4 (char->integer k)))]
    [(symbol? k)
     (case k
       [(up) "Up"] [(down) "Down"] [(left) "Left"] [(right) "Right"]
       [(home) "Home"] [(end) "End"]
       [(pageup) "PgUp"] [(pagedown) "PgDn"]
       [(insert) "Insert"] [(del) "Delete"]
       [(backtab) "Shift+Tab"]
       [(tab) "Tab"] [(enter) "Enter"] [(escape) "Esc"] [(backspace) "Backspace"]
       [(f1) "F1"] [(f2) "F2"] [(f3) "F3"] [(f4) "F4"]
       [(f5) "F5"] [(f6) "F6"] [(f7) "F7"] [(f8) "F8"]
       [(f9) "F9"] [(f10) "F10"] [(f11) "F11"] [(f12) "F12"]
       [(f13) "F13"] [(f14) "F14"] [(f15) "F15"] [(f16) "F16"]
       [(f17) "F17"] [(f18) "F18"] [(f19) "F19"] [(f20) "F20"]
       [(f21) "F21"] [(f22) "F22"] [(f23) "F23"] [(f24) "F24"]
       [(caps-lock) "CapsLock"] [(scroll-lock) "ScrollLock"] [(num-lock) "NumLock"]
       [(print-screen) "PrintScreen"] [(pause) "Pause"] [(menu) "Menu"]
       [(kp-begin) "KP Begin"] [(kp-enter) "KP Enter"]
       [(kp-add) "KP +"] [(kp-subtract) "KP -"] [(kp-multiply) "KP *"]
       [(kp-divide) "KP /"] [(kp-decimal) "KP ."] [(kp-equal) "KP ="]
       [(kp-separator) "KP ,"]
       [(kp-0) "KP0"] [(kp-1) "KP1"] [(kp-2) "KP2"] [(kp-3) "KP3"]
       [(kp-4) "KP4"] [(kp-5) "KP5"] [(kp-6) "KP6"] [(kp-7) "KP7"]
       [(kp-8) "KP8"] [(kp-9) "KP9"]
       [(kp-left) "KP Left"] [(kp-right) "KP Right"]
       [(kp-up) "KP Up"] [(kp-down) "KP Down"]
       [(kp-page-up) "KP PgUp"] [(kp-page-down) "KP PgDn"]
       [(kp-home) "KP Home"] [(kp-end) "KP End"]
       [(kp-insert) "KP Insert"] [(kp-delete) "KP Delete"]
       [else (string-replace (symbol->string k) "-" " ")])]
    [else (format "~a" k)]))

(define (event-kind ev)
  (if (key-event? ev) (key-event-type ev) 'press))

;; ── raw 层描述（参考 demo/input.rkt，并支持 EVENT-READY）──

(define (describe-mouse data)
  (cond
    [(mouse-press? data)
     (format "mouse-press ~a (~a,~a)"
             (cond [(mouse-left? data) "left"]
                   [(mouse-middle? data) "middle"]
                   [(mouse-right? data) "right"]
                   [else "?"])
             (mouse-x data) (mouse-y data))]
    [(mouse-release? data)
     (format "mouse-release (~a,~a)" (mouse-x data) (mouse-y data))]
    [(mouse-move? data)
     (format "mouse-move (~a,~a)" (mouse-x data) (mouse-y data))]
    [(mouse-scroll? data)
     (format "mouse-scroll ~a (~a,~a)"
             (if (scroll-up? data) "up" "down")
             (mouse-x data) (mouse-y data))]
    [else "mouse?"]))

(define (show-bytes data)
  (if (bytes? data)
      (let ([bs (bytes->list data)])
        (define readable
          (apply string-append
                 (for/list ([b bs])
                   (cond [(= b 27) "^["]
                         [(= b 13) "\\r"] [(= b 10) "\\n"]
                         [(<= 32 b 126) (string (integer->char b))]
                         [else (format "<~a>" b)]))))
        (format "~a  (~a)" readable bs))
      (format "~s" data)))

(define (describe-raw type data mods)
  (cond
    [(eq? type 'ready) "ready (extension parser 已规范化)"]
    [(event-null? type) "null"]
    [(event-resize? type) (format "resize ~ax~a" (get-resize-rows data) (get-resize-cols data))]
    [(event-paste? type) (format "paste (~a bytes)" (bytes-length data))]
    [(event-mouse? type) (describe-mouse data)]
    [(event-ctrl? type)
     (let ([ch (ctrl->char data)])
       (if ch (format "Ctrl+~a" ch)
           (format "Ctrl+byte~a" (event->byte data))))]
    [(event-alt? type)
     (let ([ch (alt->char data)])
       (if ch (format "Alt+~a" ch) "Alt+?"))]
    [(event-mod-seq? type)
     (define prefix (string-append
                     (if (car mods) "Ctrl+" "")
                     (if (cadr mods) "Alt+" "")
                     (if (caddr mods) "Shift+" "")))
     (define key (mod-seq->key data))
     (if key
         (format "~a~a" prefix (describe-key key))
         (let ([ch (mod-seq->char data)])
           (format "~a~a" prefix (if ch ch "?"))))]
    [(event-key? type)
     (define b (event->byte data))
     (cond [(and b (= b 9)) "Tab"]
           [(and b (memv b (list 8 127))) "Backspace"]
           [(and b (memv b (list 10 13))) "Enter"]
           [(and b (= b 27)) "Esc"]
           [(and b (= b 0)) "Ctrl+Space"]
           [(and b (<= 32 b 126)) (format "'~a'" (integer->char b))]
           [else (format "byte ~a" b)])]
    [(event-utf8? type) (format "\"~a\"" (event->string data))]
    [(event-up? type) "Up"] [(event-down? type) "Down"]
    [(event-left? type) "Left"] [(event-right? type) "Right"]
    [(event-del? type) "Delete"] [(event-insert? type) "Insert"]
    [(event-home? type) "Home"] [(event-end? type) "End"]
    [(event-pageup? type) "PgUp"] [(event-pagedown? type) "PgDn"]
    [(event-backtab? type) "Shift+Tab"]
    [(event-seq? type) (format "seq ~s" data)]
    [else (format "~a" type)]))

;; ── 规范事件描述 ─────────────────────────────────────────

(define (describe-event ev)
  (match ev
    ;; 只匹配 key-event。kitty-key-event 是它的子类型，所以不需要
    ;; 在用户代码里再写一个 kitty-key-event 分支。
    [(key-event key mods)
     (format "key-event  key=~s (~a)  mods=~a  type=~a  text=~s  shifted=~s  base=~s"
             key (describe-key key) (fmt-mods mods)
             (key-event-type ev)
             (key-event-text ev)
             (key-event-shifted-key ev)
             (key-event-base-key ev))]
    [(paste-event bytes text)
     (format "paste-event  ~a bytes  text=~s" (bytes-length bytes) text)]
    [(mouse-event action button x y mods)
     (format "mouse-event  action=~a button=~a x=~a y=~a  mods=~a"
             action button x y (fmt-mods mods))]
    [(resize-event rows cols) (format "resize-event  ~ax~a" rows cols)]
    [(null-event) "null-event"]
    [(other-event type data mods)
     (format "other-event  type=~a  data=~s  mods=~a" type data (fmt-mods mods))]))

;; ── build-input 回调探针 ────────────────────────────────

(define probe
  (let ([hit #f])
    (define (mk name) (λ args (set! hit name)))
    (define handler
      (build-input
       #:text (mk '#:text) #:key (mk '#:key) #:paste (mk '#:paste)
       #:mouse (mk '#:mouse) #:resize (mk '#:resize) #:null (mk '#:null)
       #:tab (mk '#:tab) #:backtab (mk '#:backtab) #:space (mk '#:space)
       #:enter (mk '#:enter) #:backspace (mk '#:backspace) #:escape (mk '#:escape)
       #:up (mk '#:up) #:down (mk '#:down) #:left (mk '#:left) #:right (mk '#:right)
       #:delete (mk '#:delete) #:insert (mk '#:insert) #:home (mk '#:home)
       #:end (mk '#:end) #:pageup (mk '#:pageup) #:pagedown (mk '#:pagedown)
       #:key-release (mk '#:key-release) #:key-repeat (mk '#:key-repeat)
       #:any (mk '#:any)))
    (λ (ev) (set! hit #f) (handler ev) hit)))

;; ── 滚动 / 退出 ─────────────────────────────────────────

(define (scroll-command ev)
  (and (key-event? ev)
       (plain-mods? (key-event-mods ev))
       (case (key-event-key ev)
         [(up) 'up] [(down) 'down]
         [(pageup) 'pageup] [(pagedown) 'pagedown]
         [(home) 'home] [(end) 'end]
         [else #f])))

(define (quit-key? ev)
  (and (key-event? ev)
       (not (eq? (event-kind ev) 'release))
       (char? (key-event-key ev))
       (char=? (char-upcase (key-event-key ev)) #\Q)
       (or (plain-mods? (key-event-mods ev))
           (and (mods-ctrl? (key-event-mods ev))
                (not (mods-alt? (key-event-mods ev)))))))

(define (handle-scroll! cmd)
  (case cmd
    [(up) (scroll-by! 1)]
    [(down) (scroll-by! -1)]
    [(pageup) (scroll-by! (view-h))]
    [(pagedown) (scroll-by! (- (view-h)))]
    [(home) (scroll-home!)]
    [(end) (scroll-end!)]))

(define (handle-event! type data mods ev)
  (when (resize-event? ev)
    (set! rows (max 4 (resize-event-rows ev)))
    (set! cols (max 20 (resize-event-cols ev))))

  (cond
    [(quit-key? ev)
     (set! running? #f)]

    [(scroll-command ev) =>
     (λ (cmd)
       (unless (eq? (event-kind ev) 'release)
         (handle-scroll! cmd)))]

    [(and (mouse-event? ev)
          (eq? (mouse-event-action ev) 'scroll))
     (case (mouse-event-button ev)
       [(up) (scroll-by! 3)]
       [(down) (scroll-by! -3)]
       [else (void)])]

    [else
     (set! count (add1 count))
     (append-log!
      (append
       (list
        (format "事件 #~a" count)
        (format "  raw:    type=~a  data=~a  mods=~a"
                type
                (if (eq? type 'ready) "(normalized event)" (show-bytes data))
                (fmt-mods mods))
        (format "  raw →   ~a" (describe-raw type data mods))
        (format "  event:  ~a" (describe-event ev))
        (format "  cb:     ~a" (probe ev)))
       (if (eq? type 'ready)
           '()
           (list (format "  bytes:  ~a" (show-bytes data))))
       (list "")))]))

;; ── 主循环 ───────────────────────────────────────────────

(with-kitty #:flags 3
  (λ ()
    (cursor-hide)
    (draw!)
    (let loop ()
      (when running?
        (let-values ([(type data mods) (read-event/raw)])
          (define ev (normalize-event type data mods))
          (handle-event! type data mods ev)
          (loop))))))
