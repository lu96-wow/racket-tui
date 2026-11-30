#lang racket
(require "../terminal/base.rkt" "../terminal/resize.rkt" "../terminal/config.rkt"
         "../ansi/ansi-var.rkt" "../ansi/input-var.rkt")

;; 字节分类函数

(define (utf8-multi-start? b) (>= b UTF8-2BYTE-START))

(define (utf8-length b)
  (cond [(<= UTF8-2BYTE-START b UTF8-2BYTE-END) 2]
        [(<= UTF8-3BYTE-START b UTF8-3BYTE-END) 3]
        [(<= UTF8-4BYTE-START b UTF8-4BYTE-END) 4]
        [else 1]))

(define (csi-done? b) (<= CSI-FINAL-START b CSI-FINAL-END))

;; 控制字节判定。
;; 注意顺序：TAB / LF / CR / ESC / BACKSPACE 是“单字节特殊键”，必须在
;; 通用 ctrl 分类之前排除，否则它们会被当成 Ctrl+字母（例如 0x08 会被
;; 误判为 Ctrl+H，而不是 Backspace）。
(define (ctrl-char? b)
  (and (integer? b) (<= 0 b 31)
       (not (memv b (list TAB LF CR ESC BACKSPACE)))))

;; CSI 参数解析

(define (parse-csi-params bytes)
  (let loop ([i 2] [cur 0] [ps '()])
    (if (>= i (bytes-length bytes)) (values '() 0)
        (let ([b (bytes-ref bytes i)])
          (cond [(<= ASCII-DIGIT-START b ASCII-DIGIT-END)
                 (loop (+ i 1) (+ (* cur 10) (- b ASCII-DIGIT-START)) ps)]
                [(= b CSI-PARAM-SEP)
                 (loop (+ i 1) 0 (append ps (list cur)))]
                [(csi-done? b)
                 (if (and (= i 2) (zero? cur) (null? ps))
                     (values '() b)
                     (values (append ps (list cur)) b))]
                [else (loop (+ i 1) cur ps)])))))

;; xterm 修饰码: 2=Shift 3=Alt 4=Shift+Alt 5=Ctrl 6=Shift+Ctrl 7=Alt+Ctrl 8=Shift+Alt+Ctrl
;; 即 修饰码 = 1 + shift(1) + alt(2) + ctrl(4)，解码为 (list ctrl? alt? shift?)
(define (decode-modifier-code n)
  (and (<= 2 n 8)
       (let ([m (- n 1)])
         (list (bitwise-bit-set? m 2)
               (bitwise-bit-set? m 1)
               (bitwise-bit-set? m 0)))))

;; 从 CSI 参数提取修饰三元组 (list ctrl? alt? shift?)
;; 规则：第一个参数是键码（如 1=方向键组、27=modifyOtherKeys 标志），
;;      其余参数中 2-8 为修饰码，位合并
(define (extract-modifiers ps)
  (define acc (list #f #f #f))
  (for ([p (if (null? ps) '() (cdr ps))])
    (define d (decode-modifier-code p))
    (when d
      (set! acc (list (or (car acc) (car d))
                      (or (cadr acc) (cadr d))
                      (or (caddr acc) (caddr d))))))
  acc)

;; CSI 键类型映射（xterm 编码）
;; ~ 结尾：2~Insert 3~Delete 5~PgUp 6~PgDn
;;         1~/4~/7~/8~ = 老式 Home/End
;; 注：F1-F12（11~-24~）不在终端实际可达范围内（桌面环境吞键），不映射
(define (csi-params-final->type ps final)
  (cond
    [(= final TILDE)
     (case (and (pair? ps) (car ps))
       [(1) KEY-HOME]      ; 老式 Home
       [(4) KEY-END]       ; 老式 End
       [(7) KEY-HOME]      ; VT Home
       [(8) KEY-END]       ; VT End
       [(2) KEY-INSERT]
       [(3) KEY-DELETE]
       [(5) KEY-PAGEUP]
       [(6) KEY-PAGEDOWN]
       [else EVENT-SEQ])]
    [else
     (case final
       [(65) KEY-UP]     ; CSI A
       [(66) KEY-DOWN]   ; CSI B
       [(67) KEY-RIGHT]  ; CSI C
       [(68) KEY-LEFT]   ; CSI D
       [(72) KEY-HOME]   ; CSI H
       [(70) KEY-END]    ; CSI F
       [(90) KEY-BACKTAB] ; Shift+Tab (xterm: ESC [ Z)
       [else EVENT-SEQ])]))

;; SS3 序列映射（ESC O ...）
;; DECCKM 应用光标键模式的方向键: ESC O A/B/C/D, Home=H, End=F
;; 注：F1-F4 的 SS3 形式（ESC O P/Q/R/S）不映射，理由同上
(define (ss3-final->type b3)
  (case b3
    [(65) KEY-UP]    ; A
    [(66) KEY-DOWN]  ; B
    [(67) KEY-RIGHT] ; C
    [(68) KEY-LEFT]  ; D
    [(72) KEY-HOME]  ; H
    [(70) KEY-END]   ; F
    [else EVENT-SEQ]))

;; 鼠标事件解析

(define (parse-mouse-event ps final)
  (let* ([type (car ps)]
         [x (cadr ps)]
         [y (caddr ps)]
         [button-code (bitwise-and type MOUSE-BUTTON-MASK)]
         ;; SGR 修饰位: bit2=Shift bit3=Alt bit4=Ctrl → (list ctrl? alt? shift?)
         [modifiers (let ([m (arithmetic-shift type -2)])
                      (list (bitwise-bit-set? m 2)
                            (bitwise-bit-set? m 1)
                            (bitwise-bit-set? m 0)))]
         [is-move? (bitwise-bit-set? type MOUSE-MOVE-FLAG)]
         ;; 滚轮：bit6 置位，且低 2 位为 0(上)/1(下)；修饰位在 bit2-4，
         ;; 必须用掩码判断，否则 Ctrl/Alt/Shift+滚轮 会被误判成按键。
         [is-scroll? (and (bitwise-bit-set? type MOUSE-SCROLL-BIT)
                          (<= (bitwise-and type MOUSE-BUTTON-MASK) 1))]
         [is-release? (and (= final MOUSE-RELEASE) (not is-move?) (not is-scroll?))]
         [button (case button-code
                   [(0) BUTTON-LEFT]
                   [(1) BUTTON-MIDDLE]
                   [(2) BUTTON-RIGHT]
                   [else BUTTON-UNKNOWN])]
         [action (cond
                   [is-scroll? EVENT-MOUSE-SCROLL]
                   [is-release? EVENT-MOUSE-RELEASE]
                   [is-move? EVENT-MOUSE-MOVE]
                   [else EVENT-MOUSE-PRESS])]
         [scroll-direction (cond
                             [(not is-scroll?) #f]
                             [(zero? (bitwise-and type 1)) SCROLL-UP]
                             [else SCROLL-DOWN])])
    (if scroll-direction
        (list action EVENT-MOUSE-SCROLL scroll-direction x y modifiers)
        (list action button x y modifiers))))

;; ════════════════════════════════════════════════════════════════
;; ncurses ESCDELAY 超时机制 — 解决独立 ESC 空转 + 防御性上限
;; ════════════════════════════════════════════════════════════════

;; ESCDELAY / CSI-MAX-BYTES / PASTE-MAX-BYTES 见 config.rkt

;; 带超时的单字节读取, 绝不空转 (sync/timeout 与调度器协作)
;; 返回 byte 或 #f (超时/EOF)
(define (read-byte/timeout timeout-sec)
  (define evt (sync/timeout timeout-sec (make-stdin-evt)))
  (and (bytes? evt) (= (bytes-length evt) 1) (bytes-ref evt 0)))

;; 内部解析函数

(define (read-n-bytes count)
  (let loop ([n 0] [acc (bytes)])
    (if (>= n count) acc
        (let ([b (read-byte/timeout UTF8-READ-TIMEOUT)])
          (if b
              (loop (+ n 1) (bytes-append acc (bytes b)))
              acc)))))

(define (read-csi-seq b2)
  (let loop ([acc (list ESC b2)] [left CSI-MAX-BYTES])
    (if (zero? left)
        (list->bytes acc)
        (let ([b (read-byte/timeout ESCDELAY)])
          (cond [(not b) (list->bytes acc)]
                [(csi-done? b) (list->bytes (append acc (list b)))]
                [else (loop (append acc (list b)) (sub1 left))])))))

(define (read-paste-content)
  (let loop ([acc (bytes)] [left PASTE-MAX-BYTES])
    (if (zero? left) acc
        (let ([b (read-byte/timeout PASTE-READ-TIMEOUT)])
          (cond [(not b) acc]
              [(= b ESC)
               (define b2 (read-byte/timeout ESCDELAY))
               (cond [(not b2) (bytes-append acc (bytes ESC))]
                     [(= b2 CSI-OPEN)
                      (define b3 (read-byte/timeout ESCDELAY))
                      (define b4 (read-byte/timeout ESCDELAY))
                      (define b5 (read-byte/timeout ESCDELAY))
                      (if (and b3 b4 b5
                               (= b3 BRACKETED-PASTE-END-1)
                               (= b4 BRACKETED-PASTE-END-2)
                               (= b5 BRACKETED-PASTE-END-3))
                          (begin (read-byte/timeout ESCDELAY) acc)
                          (loop (bytes-append acc
                                   (bytes ESC) (bytes b2)
                                   (bytes b3) (bytes b4) (bytes b5))
                                (sub1 left)))]
                     [else (loop (bytes-append acc (bytes ESC) (bytes b2))
                                 (sub1 left))])]
              [else (loop (bytes-append acc (bytes b))
                          (sub1 left))])))))

;; ════════════════════════════════════════════════════════════════
;; 键解析协议 — 可插拔分发点
;;
;; current-key-protocol 只表示“当前会话启用了哪种协议”，默认 'ansi。
;; 真正的 CSI 扩展点是 current-csi-event-parser：
;;   #f 或 (-> bytes (or/c event? #f))
;; 它拿到已经成帧的整段 CSI 字节，返回规范事件或 #f（表示不认领，
;; 继续走 base 的 legacy ANSI 解析）。kitty 等扩展协议只实现这个
;; 纯函数，不需要复制读取循环、鼠标/粘贴/resize 逻辑。
;; ════════════════════════════════════════════════════════════════
(define current-key-protocol (make-parameter 'ansi))
(define current-csi-event-parser (make-parameter #f))

;; 首字节分类（纯函数，供 read-event-ansi 与回归测试共用）
;; 顺序要求：单字节特殊键（TAB/LF/CR/ESC/BACKSPACE）必须在 ctrl 之前排除。
(define (classify-byte b)
  (cond [(ctrl-char? b) 'ctrl]
        [(= b ESC) 'escape]
        [(utf8-multi-start? b) 'utf8]
        [else 'key]))

;; read-event 核心 — ESC 后用 ESCDELAY 超时区分独立 ESC vs 序列
;; （ANSI 协议解析器）
(define (read-event-ansi first)
  (case (classify-byte first)
    [(ctrl) (values EVENT-CTRL (bytes first) #f)]
    [(escape)
         (define b2 (read-byte/timeout ESCDELAY))
         (cond [(not b2) (values EVENT-KEY (bytes first) #f)]    ; 独立 ESC
               [(= b2 CSI-SS3)
                (define b3 (read-byte/timeout ESCDELAY))
                (if (not b3)
                    ;; 只有 ESC O：Alt+O（SS3 序列至少还有一个终结字节）
                    (values EVENT-ALT (bytes first b2) #f)
                    (let ([seq (bytes first b2 b3)])
                      (values (ss3-final->type b3) seq #f)))]
               [(= b2 CSI-OPEN)
                (define seq (read-csi-seq b2))
                (let-values ([(ps final) (parse-csi-params seq)])
                  (cond
                    [(and (= final TILDE)
                          (= (bytes-length seq) CSI-PASTE-SEQ-LEN)
                          (= (bytes-ref seq 2) BRACKETED-PASTE-START-1)
                          (= (bytes-ref seq 3) BRACKETED-PASTE-START-2)
                          (= (bytes-ref seq 4) BRACKETED-PASTE-START-3))
                     (define content (read-paste-content))
                     (values EVENT-PASTE content #f)]
                    [(and (memv final (list MOUSE-EVENT MOUSE-RELEASE))
                          (>= (length ps) 3))
                     (values EVENT-MOUSE (parse-mouse-event ps final) #f)]
                    [else
                     ;; 扩展协议（kitty）优先；不认识则回退到 legacy ANSI。
                     ;; paste/mouse 已在上面处理，扩展 parser 不会误吞它们。
                     (let ([parsed
                            (and (current-csi-event-parser)
                                 ((current-csi-event-parser) seq))])
                       (if parsed
                           (values EVENT-READY parsed #f)
                           (let ([mods (extract-modifiers ps)])
                             (if (or (car mods) (cadr mods) (caddr mods))
                                 (values EVENT-MOD seq mods)
                                 (values (csi-params-final->type ps final)
                                         seq #f)))))]))]
               [(<= ASCII-PRINTABLE-START b2 ASCII-PRINTABLE-END)
                (values EVENT-ALT (bytes first b2) #f)]
               [(utf8-multi-start? b2)
                ;; Alt + 非 ASCII 字符（ESC + UTF-8 字节）
                (define rest (read-n-bytes (sub1 (utf8-length b2))))
                (values EVENT-ALT (bytes-append (bytes first b2) rest) #f)]
               [else
                ;; ESC + 控制/特殊字节：默认 xterm 下 Alt[+Ctrl]+字母/键 的编码
                ;; （如 Ctrl+Alt+x = ESC ^X）。TAB/LF/CR/BS 是独立特殊键，
                ;; 不算 Ctrl+字母；具体键值在 normalize-event 的 'mod-seq
                ;; 分支还原。
                (define ctrl-letter?
                  (and (<= 1 b2 26)
                       (not (memv b2 (list TAB LF CR BACKSPACE)))))
                (values EVENT-MOD (bytes first b2)
                        (list ctrl-letter? #t #f))])]
        [(utf8)
         (define rest (read-n-bytes (sub1 (utf8-length first))))
         (values EVENT-UTF8 (bytes-append (bytes first) rest) #f)]
    [else (values EVENT-KEY (bytes first) #f)]))

;; 协议分发
(define (read-event-impl first)
  (case (current-key-protocol)
    [(ansi kitty) (read-event-ansi first)]
    [else (error 'read-event
                 "unknown key protocol: ~a" (current-key-protocol))]))

;; resize 监控 — 见 terminal/resize.rkt: signalfd 事件, 无轮询线程
;; read-event 的 sync 统一等 stdin-evt + resize-evt, 调度器协作, 零 CPU

;; ════════════════════════════════════════════════════════════════
;; 事件源注册 — 让外部可 sync 的事件并入 read-event 的等待集合
;;
;; with-tui 建立注册表（parameter 里的 box），会话内用 on-source 注册；
;; read-event 的 sync 自动带上它们：源就绪 → 跑它的 proc，再继续等，
;; 只把 tui 事件返回给上层。于是 loop / build-input / 键盘判别都不用改。
;; ════════════════════════════════════════════════════════════════

(struct source (evt proc) #:transparent)
;; evt  : evt?            用户自己的可 sync 事件（async-channel / alarm-evt / fd-evt …）
;; proc : (-> any/c any)  就绪时在事件循环线程里执行；返回值丢弃（通常在其中重绘）

(define current-source-registry (make-parameter #f))
;; #f | box（当前会话已注册的 source 列表）

;; 建立一次会话的注册表（with-tui 用）。
(define (call-with-source-registry thunk)
  (parameterize ([current-source-registry (box '())])
    (thunk)))

;; 在当前 TUI 会话内注册一个事件源。→ void
(define (on-source evt proc)
  (define reg (current-source-registry))
  (unless reg
    (error 'on-source "必须在 with-tui 会话内注册事件源"))
  (set-box! reg (cons (source evt proc) (unbox reg))))

;; 已注册源 → 内联处理器的 evt 列表；处理器结果一律 void，
;; 供 read-event 用它区分「tui 事件」和「额外源」（bytes / pair / #f）。
(define (registered-source-evts)
  (define reg (current-source-registry))
  (if reg
      (for/list ([s (in-list (unbox reg))])
        (handle-evt (source-evt s) (λ (x) ((source-proc s) x) (void))))
      '()))

;; read-event/raw 的 sync 统一等 stdin / resize / 已注册事件源
;; 阻塞模式, 零 CPU, 等价于 ncurses getch()
;;
;; 注意：这是字节级原始接口，返回 (values type data mods)，其中 data 类型
;; 随事件种类在 bytes/list/pair 之间漂移。高层应优先用 io/event.rkt 的
;; read-event（返回规范化的 event? 结构体）。
(define (read-event/raw)
  (let loop ()
    (define evt (apply sync (make-stdin-evt) (make-resize-evt) (registered-source-evts)))
    (cond [(bytes? evt)
           ;; stdin 来了 1 个字节
           (read-event-impl (bytes-ref evt 0))]
          [(pair? evt)
           ;; resize 事件: (rows . cols)
           (values EVENT-RESIZE evt #f)]
          [(not evt)
           ;; resize ioctl 失败（make-resize-evt 返回 #f）
           (values EVENT-NULL (bytes) #f)]
          [(void? evt)
           ;; 额外源已就绪：proc 已跑完 → 继续等 tui 事件
           (loop)]
          [else
           ;; 理论上到不了；防御性返回 null 而不是死循环
           (values EVENT-NULL (bytes) #f)])))

;; 非阻塞版本, 等价于 ncurses timeout(0) getch()
;; 无事件时 evt 为 #f (sync/timeout 返回), 返回 EVENT-NULL
(define (read-event-noblock/raw)
  ;; sync/timeout 避免 CPU 空转，~60fps 足够流式刷新
  (define evt (apply sync/timeout 0.016 (make-stdin-evt) (make-resize-evt)
                     (registered-source-evts)))
  (cond [(bytes? evt)
         (read-event-impl (bytes-ref evt 0))]
        [(pair? evt)
         (values EVENT-RESIZE evt #f)]
        [else (values EVENT-NULL (bytes) #f)]))

;; 底层事件类型判断

(define (event-null? t)     (eq? t EVENT-NULL))
(define (event-key? t)      (eq? t EVENT-KEY))
(define (event-utf8? t)     (eq? t EVENT-UTF8))
(define (event-seq? t)      (eq? t EVENT-SEQ))
(define (event-ctrl? t)     (eq? t EVENT-CTRL))
(define (event-alt? t)      (eq? t EVENT-ALT))
(define (event-mod-seq? t)  (eq? t EVENT-MOD))
(define (event-resize? t)   (eq? t EVENT-RESIZE))
(define (event-up? t)       (eq? t KEY-UP))
(define (event-down? t)     (eq? t KEY-DOWN))
(define (event-left? t)     (eq? t KEY-LEFT))
(define (event-right? t)    (eq? t KEY-RIGHT))
(define (event-del? t)      (eq? t KEY-DELETE))
(define (event-insert? t)   (eq? t KEY-INSERT))
(define (event-home? t)     (eq? t KEY-HOME))
(define (event-end? t)      (eq? t KEY-END))
(define (event-pageup? t)   (eq? t KEY-PAGEUP))
(define (event-pagedown? t) (eq? t KEY-PAGEDOWN))
(define (event-backtab? t)  (eq? t KEY-BACKTAB))
(define (event-mouse? t)    (eq? t EVENT-MOUSE))
(define (event-paste? t)    (eq? t EVENT-PASTE))

;; 高层语义化事件判断
;; 注意：这些判断应该放在 event-key? 之前使用

(define (event-tab? t d)
  (and (eq? t EVENT-KEY) (bytes? d) (= (bytes-length d) 1) (= (bytes-ref d 0) TAB)))

(define (event-space? t d)
  (and (eq? t EVENT-KEY) (bytes? d) (= (bytes-length d) 1) (= (bytes-ref d 0) SPACE)))

(define (event-backspace? t d)
  (and (eq? t EVENT-KEY) (bytes? d) (= (bytes-length d) 1)
       (memv (bytes-ref d 0) (list BACKSPACE DELETE))))

(define (event-enter? t d)
  (and (eq? t EVENT-KEY) (bytes? d) (= (bytes-length d) 1)
       (memv (bytes-ref d 0) (list LF CR))))

(define (event-escape? t d)
  (and (eq? t EVENT-KEY) (bytes? d) (= (bytes-length d) 1) (= (bytes-ref d 0) ESC)))

;; 鼠标事件子类型判断

(define (mouse-press? detail)   (eq? (car detail) EVENT-MOUSE-PRESS))
(define (mouse-release? detail) (eq? (car detail) EVENT-MOUSE-RELEASE))
(define (mouse-move? detail)    (eq? (car detail) EVENT-MOUSE-MOVE))
(define (mouse-scroll? detail)  (eq? (car detail) EVENT-MOUSE-SCROLL))

(define (mouse-left? detail)   (eq? (cadr detail) BUTTON-LEFT))
(define (mouse-middle? detail) (eq? (cadr detail) BUTTON-MIDDLE))
(define (mouse-right? detail)  (eq? (cadr detail) BUTTON-RIGHT))

(define (scroll-up? detail)   (eq? (caddr detail) SCROLL-UP))
(define (scroll-down? detail) (eq? (caddr detail) SCROLL-DOWN))

(define (mouse-x d)
  (if (eq? (car d) EVENT-MOUSE-SCROLL)
      (cadddr d)
      (caddr d)))

(define (mouse-y d)
  (if (eq? (car d) EVENT-MOUSE-SCROLL)
      (car (cddddr d))
      (cadddr d)))

(define (get-mouse-pos d) (values (mouse-x d) (mouse-y d)))
(define (mouse-modifiers d) (last d))

;; 数据提取辅助函数

(define (ctrl->char d)
  (and (bytes? d) (= (bytes-length d) 1)
       (let ([b (bytes-ref d 0)])
         (and (<= 1 b 26) (integer->char (+ b 64))))))

;; Alt 事件 data = ESC + 被修饰内容的 UTF-8 字节
;; 统一返回 char?（与 ctrl->char 对齐），ESC 之后按 UTF-8 解码取首字符
(define (alt->char d)
  (and (bytes? d) (>= (bytes-length d) 2)
       (let ([s (with-handlers ([exn:fail? (λ (_) #f)])
                  (bytes->string/utf-8 (subbytes d 1)))])
         (and s (positive? (string-length s)) (string-ref s 0)))))

;; 在 [1, hi] 内从后往前找第一个 ';'，返回下标或 #f
(define (find-last-sep d hi)
  (let loop ([i hi])
    (cond [(< i 1) #f]
          [(= (bytes-ref d i) CSI-PARAM-SEP) i]
          [else (loop (sub1 i))])))

;; 解析 [lo, hi) 区间内纯数字，含非数字返回 #f
(define (parse-number d lo hi)
  (let loop ([i lo] [acc 0])
    (if (>= i hi)
        acc
        (let ([b (bytes-ref d i)])
          (if (<= ASCII-DIGIT-START b ASCII-DIGIT-END)
              (loop (+ i 1) (+ (* acc 10) (- b ASCII-DIGIT-START)))
              #f)))))

;; xterm modifyOtherKeys 格式: ESC [ 27 ; mods ; code ~
;; 返回 code（字符码点），非该格式返回 #f
;; 例: ESC [ 27 ; 5 ; 120 ~ = Ctrl+Alt+x → 120
;; code 是最后一个 ';' 与结尾 '~' 之间的数字
(define (parse-modify-other-keys-code d)
  (define n (bytes-length d))
  (and (>= n 9)
       (= (bytes-ref d 0) ESC)
       (= (bytes-ref d 1) CSI-OPEN)
       (= (bytes-ref d (sub1 n)) TILDE)
       (let ([last-sep (find-last-sep d (- n 2))])
         (and last-sep
              (parse-number d (+ last-sep 1) (sub1 n))))))

;; modifyOtherKeys 字符型 → char?；其余（含方向键等导航键型）→ #f
;; 注：不再用"末字节"兜底，否则 ESC [ 1;5A (Ctrl+Up) 会被误判为 #\A
(define (mod-seq->char d)
  (and (bytes? d)
       (let ([code (parse-modify-other-keys-code d)])
         (and code
              (<= 0 code #x10FFFF)
              (not (<= #xD800 code #xDFFF))
              (integer->char code)))))

;; 解析 CSI 序列第一个数字参数（从下标 2 开始）
;; 例: ESC [ 5;5~ → 5
(define (mod-seq-first-param d)
  (let loop ([i 2] [acc 0])
    (define b (bytes-ref d i))
    (if (<= ASCII-DIGIT-START b ASCII-DIGIT-END)
        (loop (+ i 1) (+ (* acc 10) (- b ASCII-DIGIT-START)))
        acc)))

;; 从 mod-seq data 提取修饰导航键符号（'up 'down 'home 'end 'left 'right
;; 'pageup 'pagedown 'insert 'delete 'backtab）。
;; 字符型（modifyOtherKeys: ESC [ 27;...~）返回 #f。
(define (mod-seq->key d)
  (define n (bytes-length d))
  (define last (and (> n 2) (bytes-ref d (sub1 n))))
  (cond
    ;; ESC [ 27;...~ → modifyOtherKeys 字符型
    [(and (>= n 4)
          (= (bytes-ref d 0) ESC)
          (= (bytes-ref d 1) CSI-OPEN)
          (= (bytes-ref d 2) 50)   ; '2'
          (= (bytes-ref d 3) 55))  ; '7'
     #f]
    ;; ~ 结尾：功能键修饰形式（ESC [ 5;5~ = Ctrl+PgUp 等）
    [(eqv? last TILDE)
     (case (mod-seq-first-param d)
       [(2) KEY-INSERT] [(3) KEY-DELETE]
       [(5) KEY-PAGEUP] [(6) KEY-PAGEDOWN]
       [(1) KEY-HOME]   [(4) KEY-END]
       [else #f])]
    ;; 字母结尾：方向键 / Home / End / Shift+Tab
    [else
     (case last
       [(65) KEY-UP] [(66) KEY-DOWN] [(67) KEY-RIGHT] [(68) KEY-LEFT]
       [(72) KEY-HOME] [(70) KEY-END]
       [(90) KEY-BACKTAB]
       [else #f])]))

(define (get-resize-rows d) (car d))
(define (get-resize-cols d) (cdr d))
(define (get-resize-size d) (values (car d) (cdr d)))

(define (event->string d)
  (with-handlers ([exn:fail? (const "")])
    (bytes->string/utf-8 d)))

(define (event->byte d)
  (and (= (bytes-length d) 1) (bytes-ref d 0)))

;; 导出

(provide read-event/raw read-event-noblock/raw
         on-source call-with-source-registry
         current-key-protocol current-csi-event-parser
         classify-byte
         event-null? event-key? event-utf8? event-seq? event-ctrl? event-alt?
         event-mod-seq? event-resize? event-up? event-down? event-left? event-right?
         event-del? event-insert? event-home? event-end? event-pageup? event-pagedown?
         event-backtab?
         event-mouse? event-paste?
         event-tab? event-space? event-backspace? event-enter? event-escape?
         mouse-press? mouse-release? mouse-move? mouse-scroll?
         mouse-left? mouse-middle? mouse-right?
         scroll-up? scroll-down?
         mouse-x mouse-y get-mouse-pos
         mouse-modifiers
         ctrl->char alt->char mod-seq->char mod-seq->key
         get-resize-rows get-resize-cols get-resize-size event->string event->byte)