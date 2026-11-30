#lang racket

;; ════════════════════════════════════════════════════════════════
;; base-kitty/graphics.rkt —— kitty graphics 纯格式化
;;
;; APC:  ESC _ G <control> ; <base64 payload> ESC \
;; 数据按 4096 字节分块；除最后一块外，每块用 m=1。
;; 这里只返回字节，不写端口。
;; ════════════════════════════════════════════════════════════════

(require racket/string)

(provide (struct-out kitty-image)
         (struct-out kitty-payload)
         make-kitty-payload
         format-kitty-graphics-command
         format-kitty-graphics-query
         format-kitty-graphics-delete
         format-kitty-graphics-delete-all
         format-kitty-image
         format-kitty-transmit
         format-kitty-place
         format-kitty-virtual-placement
         format-kitty-delete-placement
         format-kitty-feature-query
         kitty-unicode-feature-reply?
         format-kitty-unicode-placeholder
         kitty-placeholder-char
         kitty-placeholder-diacritic)

;; id     : exact-positive-integer?
;; width  : exact-positive-integer?（非 PNG 必需；PNG 可为 #f）
;; height : exact-positive-integer?
;; format : 'rgb | 'rgba | 'png | 'indexed | 'indexed-alpha
;;          → kitty 的 f=24 / f=32 / f=100 / f=8 / f=16
;; data   : bytes?（直接传输，t=d）或 kitty-payload?
;;
;; 本模块不解析、不缩放、不做色彩空间转换：data 原样进入 payload，
;; 只按协议要求做 base64 和 4096 字节分块。
(struct kitty-image (id width height format data) #:transparent)

;; ── 载荷描述（t / o / S / O 键）─────────────────────────
;; medium 决定数据从哪里来，我们不打开文件、不读共享内存：
;;   'direct     t=d  payload 就在 APC 里（由本模块 base64 + 分块）
;;   'file       t=f  普通文件，data 是路径
;;   'temp-file  t=t  临时文件，data 是路径（终端读完删除）
;;   'shm        t=s  POSIX 共享内存对象，data 是对象名
;; compression : #f | 'zlib          → o=z（调用方自己压缩）
;; offset      : #f | exact-nonnegative-integer?  → O（文件/共享内存）
;; size        : #f | exact-positive-integer?    → S
(struct kitty-payload (data medium compression offset size)
  #:transparent)

(define (make-kitty-payload data
                            #:medium [medium 'direct]
                            #:compression [compression #f]
                            #:offset [offset #f]
                            #:size [size #f])
  (kitty-payload data medium compression offset size))

;; U+10EEEE 是 kitty 的 Unicode placeholder 字符。
;; 行/列/高位字节用一组 combining marks 表示；顺序来自 kitty 的
;; gen/rowcolumn-diacritics.txt（index = 数值）。
(define kitty-placeholder-char (string (integer->char #x10EEEE)))

(define kitty-placeholder-diacritics
  (vector
   #x0305 #x030D #x030E #x0310 #x0312 #x033D #x033E #x033F #x0346 #x034A #x034B #x034C #x0350 #x0351 #x0352 #x0357
   #x035B #x0363 #x0364 #x0365 #x0366 #x0367 #x0368 #x0369 #x036A #x036B #x036C #x036D #x036E #x036F #x0483 #x0484
   #x0485 #x0486 #x0487 #x0592 #x0593 #x0594 #x0595 #x0597 #x0598 #x0599 #x059C #x059D #x059E #x059F #x05A0 #x05A1
   #x05A8 #x05A9 #x05AB #x05AC #x05AF #x05C4 #x0610 #x0611 #x0612 #x0613 #x0614 #x0615 #x0616 #x0617 #x0657 #x0658
   #x0659 #x065A #x065B #x065D #x065E #x06D6 #x06D7 #x06D8 #x06D9 #x06DA #x06DB #x06DC #x06DF #x06E0 #x06E1 #x06E2
   #x06E4 #x06E7 #x06E8 #x06EB #x06EC #x0730 #x0732 #x0733 #x0735 #x0736 #x073A #x073D #x073F #x0740 #x0741 #x0743
   #x0745 #x0747 #x0749 #x074A #x07EB #x07EC #x07ED #x07EE #x07EF #x07F0 #x07F1 #x07F3 #x0816 #x0817 #x0818 #x0819
   #x081B #x081C #x081D #x081E #x081F #x0820 #x0821 #x0822 #x0823 #x0825 #x0826 #x0827 #x0829 #x082A #x082B #x082C
   #x082D #x0951 #x0953 #x0954 #x0F82 #x0F83 #x0F86 #x0F87 #x135D #x135E #x135F #x17DD #x193A #x1A17 #x1A75 #x1A76
   #x1A77 #x1A78 #x1A79 #x1A7A #x1A7B #x1A7C #x1B6B #x1B6D #x1B6E #x1B6F #x1B70 #x1B71 #x1B72 #x1B73 #x1CD0 #x1CD1
   #x1CD2 #x1CDA #x1CDB #x1CE0 #x1DC0 #x1DC1 #x1DC3 #x1DC4 #x1DC5 #x1DC6 #x1DC7 #x1DC8 #x1DC9 #x1DCB #x1DCC #x1DD1
   #x1DD2 #x1DD3 #x1DD4 #x1DD5 #x1DD6 #x1DD7 #x1DD8 #x1DD9 #x1DDA #x1DDB #x1DDC #x1DDD #x1DDE #x1DDF #x1DE0 #x1DE1
   #x1DE2 #x1DE3 #x1DE4 #x1DE5 #x1DE6 #x1DFE #x20D0 #x20D1 #x20D4 #x20D5 #x20D6 #x20D7 #x20DB #x20DC #x20E1 #x20E7
   #x20E9 #x20F0 #x2CEF #x2CF0 #x2CF1 #x2DE0 #x2DE1 #x2DE2 #x2DE3 #x2DE4 #x2DE5 #x2DE6 #x2DE7 #x2DE8 #x2DE9 #x2DEA
   #x2DEB #x2DEC #x2DED #x2DEE #x2DEF #x2DF0 #x2DF1 #x2DF2 #x2DF3 #x2DF4 #x2DF5 #x2DF6 #x2DF7 #x2DF8 #x2DF9 #x2DFA
   #x2DFB #x2DFC #x2DFD #x2DFE #x2DFF #xA66F #xA67C #xA67D #xA6F0 #xA6F1 #xA8E0 #xA8E1 #xA8E2 #xA8E3 #xA8E4 #xA8E5
   #xA8E6 #xA8E7 #xA8E8 #xA8E9 #xA8EA #xA8EB #xA8EC #xA8ED #xA8EE #xA8EF #xA8F0 #xA8F1 #xAAB0 #xAAB2 #xAAB3 #xAAB7
   #xAAB8 #xAABE #xAABF #xAAC1 #xFE20 #xFE21 #xFE22 #xFE23 #xFE24 #xFE25 #xFE26 #x10A0F #x10A38 #x1D185 #x1D186 #x1D187
   #x1D188 #x1D189 #x1D1AA #x1D1AB #x1D1AC #x1D1AD #x1D242 #x1D243 #x1D244))

(define (kitty-placeholder-diacritic n)
  (unless (and (exact-nonnegative-integer? n)
               (< n (vector-length kitty-placeholder-diacritics)))
    (error 'kitty-placeholder-diacritic
           "diacritic index out of range: ~a" n))
  (integer->char (vector-ref kitty-placeholder-diacritics n)))


;; 本地 base64，避免给包增加 net-lib 依赖。
(define base64-table
  "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")

(define (b64-char n)
  (string-ref base64-table (bitwise-and n 63)))

(define (base64-encode-bytes bs)
  (define out (open-output-bytes))
  (define len (bytes-length bs))
  (let loop ([i 0])
    (define remain (- len i))
    (cond
      [(zero? remain) (get-output-bytes out)]
      [(>= remain 3)
       (define b0 (bytes-ref bs i))
       (define b1 (bytes-ref bs (+ i 1)))
       (define b2 (bytes-ref bs (+ i 2)))
       (define n (bitwise-ior (arithmetic-shift b0 16)
                              (arithmetic-shift b1 8)
                              b2))
       (write-char (b64-char (arithmetic-shift n -18)) out)
       (write-char (b64-char (arithmetic-shift n -12)) out)
       (write-char (b64-char (arithmetic-shift n -6)) out)
       (write-char (b64-char n) out)
       (loop (+ i 3))]
      [else
       (define b0 (bytes-ref bs i))
       (define b1 (and (= remain 2) (bytes-ref bs (+ i 1))))
       (define n (bitwise-ior (arithmetic-shift b0 16)
                              (if b1 (arithmetic-shift b1 8) 0)))
       (write-char (b64-char (arithmetic-shift n -18)) out)
       (write-char (b64-char (arithmetic-shift n -12)) out)
       (write-char (if b1 (b64-char (arithmetic-shift n -6)) #\=) out)
       (write-char #\= out)
       (get-output-bytes out)])))

(define CHUNK 4096)

(define (chunks bs n)
  (let loop ([i 0] [acc '()])
    (if (>= i (bytes-length bs))
        (reverse acc)
        (let ([end (min (bytes-length bs) (+ i n))])
          (loop end (cons (subbytes bs i end) acc))))))

(define (apc control payload)
  (bytes-append #"\e_G"
                (string->bytes/utf-8 control)
                #";"
                payload
                #"\e\\"))

(define (apc-command control)
  (bytes-append #"\e_G" (string->bytes/utf-8 control) #"\e\\"))

;; 发送一条 kitty graphics 命令。control 不应包含 m（由本函数管理）。
;; 返回 (listof bytes)，每项是一条 APC。
(define (format-kitty-graphics-command control payload)
  (unless (bytes? payload)
    (error 'format-kitty-graphics-command "payload must be bytes, got ~a" payload))
  (define encoded (base64-encode-bytes payload))
  (define cs (chunks encoded CHUNK))
  ;; 空 payload 也要发一条，便于 delete/query 之类的调用方复用。
  (define chunks* (if (null? cs) (list #"") cs))
  (for/list ([c (in-list chunks*)]
             [i (in-naturals)])
    (define last? (= i (sub1 (length chunks*))))
    (define m (if last? "m=0" "m=1"))
    (define ctl (if (zero? i)
                    (if (string=? control "")
                        m
                        (format "~a,~a" control m))
                    m))
    (apc ctl c)))

(define (format-kitty-graphics-query)
  ;; 官方推荐的查询：1×1 RGB 空图 + a=q。
  (list #"\e_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\e\\"))

(define (format-kitty-graphics-delete id)
  (unless (exact-positive-integer? id)
    (error 'format-kitty-graphics-delete "id must be positive, got ~a" id))
  (list (apc-command (format "a=d,d=I,i=~a" id))))

(define (format-kitty-graphics-delete-all)
  (list (apc-command "a=d,d=A")))

(define (format->kitty-format fmt)
  (case fmt
    [(rgb) 24]
    [(rgba) 32]
    [(png) 100]
    [(indexed) 8]
    [(indexed-alpha) 16]
    [else (error 'kitty-image
                 "format must be 'rgb, 'rgba, 'png, 'indexed or 'indexed-alpha, got ~a"
                 fmt)]))

;; 每像素字节数；非 PNG 格式必须精确匹配 s*v*bpp。
(define (bytes-per-pixel fmt)
  (case fmt
    [(rgb) 3]
    [(rgba) 4]
    [(indexed) 1]
    [(indexed-alpha) 2]
    [else #f]))

;; 校验 kitty-payload，返回 (values data medium compression offset size)。
(define (check-payload! who fmt data)
  (define p (cond
              [(bytes? data) (make-kitty-payload data)]
              [(kitty-payload? data) data]
              [else (error who "data must be bytes or a kitty-payload, got ~a" data)]))
  (define d (kitty-payload-data p))
  (define medium (kitty-payload-medium p))
  (define compression (kitty-payload-compression p))
  (define offset (kitty-payload-offset p))
  (define size (kitty-payload-size p))
  (unless (memq medium '(direct file temp-file shm))
    (error who "medium must be 'direct, 'file, 'temp-file or 'shm, got ~a" medium))
  (case medium
    [(direct)
     (unless (bytes? d)
       (error who "payload data must be bytes for the 'direct medium, got ~a" d))]
    [(file temp-file)
     (unless (path-string? d)
       (error who "payload data must be a path for the ~a medium, got ~a" medium d))]
    [(shm)
     (unless (string? d)
       (error who "payload data must be a shared-memory name string for the 'shm medium, got ~a" d))])
  (unless (memq compression '(#f zlib))
    (error who "compression must be #f or 'zlib, got ~a" compression))
  (when (and offset (not (exact-nonnegative-integer? offset)))
    (error who "offset must be #f or a nonnegative integer, got ~a" offset))
  (when (and size (not (exact-positive-integer? size)))
    (error who "size must be #f or a positive integer, got ~a" size))
  (when (and offset (eq? medium 'direct))
    (error who "offset (O) is only valid for 'file, 'temp-file or 'shm payloads"))
  ;; kitty: PNG + 压缩且直接传输时，必须提供未压缩 PNG 数据的大小。
  (when (and (eq? compression 'zlib) (eq? fmt 'png) (eq? medium 'direct) (not size))
    (error who "compressed PNG data sent directly requires size (S)"))
  (values d medium compression offset size))

;; 路径/共享内存名在协议里同样要 base64，先转成原始字节。
(define (payload-bytes medium data)
  (case medium
    [(direct) data]
    [(file temp-file) (path->bytes (if (path? data) data (string->path data)))]
    [(shm) (string->bytes/utf-8 data)]))

;; t / o / S / O 控制键；direct + 无压缩时为空。
(define (payload-controls medium compression offset size)
  (append
   (case medium
     [(direct) '()]
     [(file) (list "t=f")]
     [(temp-file) (list "t=t")]
     [(shm) (list "t=s")])
   (if (eq? compression 'zlib) (list "o=z") '())
   (if size (list (format "S=~a" size)) '())
   (if offset (list (format "O=~a" offset)) '())))

(define (check-image! who img)
  (unless (kitty-image? img)
    (error who "expected kitty-image, got ~a" img))
  (define id (kitty-image-id img))
  (define fmt (kitty-image-format img))
  (define w (kitty-image-width img))
  (define h (kitty-image-height img))
  (define data (kitty-image-data img))
  (unless (and (exact-integer? id) (<= 1 id #xFFFFFFFF))
    (error who "id must be in 1..4294967295, got ~a" id))
  (format->kitty-format fmt)
  (define-values (d medium compression offset size) (check-payload! who fmt data))
  (define payload (payload-bytes medium d))
  (unless (eq? fmt 'png)
    (unless (and (exact-positive-integer? w) (exact-positive-integer? h))
      (error who "width/height must be positive for ~a" fmt))
    ;; 只有直接传输时我们才看得到字节数；文件/共享内存大小由终端负责。
    (when (eq? medium 'direct)
      (define expected (* w h (bytes-per-pixel fmt)))
      (unless (= (bytes-length payload) expected)
        (error who "expected ~a bytes for ~ax~a ~a, got ~a"
               expected w h fmt (bytes-length payload)))))
  (values id w h fmt payload medium compression offset size))

(define (image-size-controls w h fmt)
  (if (eq? fmt 'png)
      '()
      (list (format "s=~a" w) (format "v=~a" h))))

(define (quiet-control quiet?)
  (if quiet? (list "q=2") '()))

(define (format-kitty-image img
                            #:cursor-move? [cursor-move? #f]
                            #:quiet? [quiet? #t])
  (define-values (id w h fmt payload medium compression offset size)
    (check-image! 'format-kitty-image img))
  (define ctl
    (string-join
     (append
      (list "a=T" (format "f=~a" (format->kitty-format fmt)))
      (image-size-controls w h fmt)
      (list (format "i=~a" id))
      (payload-controls medium compression offset size)
      (if cursor-move? '() (list "C=1"))
      (quiet-control quiet?))
     ","))
  (format-kitty-graphics-command ctl payload))

;; 只传输，不显示。配合 a=p 使用。
(define (format-kitty-transmit img #:quiet? [quiet? #t])
  (define-values (id w h fmt payload medium compression offset size)
    (check-image! 'format-kitty-transmit img))
  (define ctl
    (string-join
     (append
      (list "a=t" (format "f=~a" (format->kitty-format fmt)))
      (image-size-controls w h fmt)
      (list (format "i=~a" id))
      (payload-controls medium compression offset size)
      (quiet-control quiet?))
     ","))
  (format-kitty-graphics-command ctl payload))

(define (check-placement-id who id)
  (unless (and (exact-integer? id) (<= 1 id #xFFFFFF))
    (error who "placement id must be in 1..16777215, got ~a" id))
  id)

(define (format-kitty-command control)
  (list (apc-command control)))

;; 显示一张已经传输过的图片。默认 C=1（不移动光标）。
(define (format-kitty-place image-id placement-id
                            #:columns [columns #f]
                            #:rows [rows #f]
                            #:x [x #f]
                            #:y [y #f]
                            #:z [z #f]
                            #:cursor-move? [cursor-move? #f]
                            #:quiet? [quiet? #t])
  (unless (and (exact-integer? image-id) (<= 1 image-id #xFFFFFFFF))
    (error 'format-kitty-place "image id must be in 1..4294967295, got ~a" image-id))
  (when placement-id (check-placement-id 'format-kitty-place placement-id))
  (for ([v (in-list (list columns rows))] [name (in-list '(columns rows))])
    (when (and v (not (exact-positive-integer? v)))
      (error 'format-kitty-place "~a must be positive, got ~a" name v)))
  (define ctl
    (string-join
     (append
      (list "a=p" (format "i=~a" image-id))
      (if (and placement-id (positive? placement-id))
          (list (format "p=~a" placement-id))
          '())
      (if columns (list (format "c=~a" columns)) '())
      (if rows (list (format "r=~a" rows)) '())
      (if x (list (format "X=~a" x)) '())
      (if y (list (format "Y=~a" y)) '())
      (if z (list (format "z=~a" z)) '())
      (if cursor-move? '() (list "C=1"))
      (quiet-control quiet?))
     ","))
  (format-kitty-command ctl))

;; Unicode placeholder 的 virtual placement（不可见，只作为原型）。
(define (format-kitty-virtual-placement image-id placement-id columns rows
                                        #:quiet? [quiet? #t])
  (unless (and (exact-integer? image-id) (<= 1 image-id #xFFFFFFFF))
    (error 'format-kitty-virtual-placement
           "image id must be in 1..4294967295, got ~a" image-id))
  (when placement-id (check-placement-id 'format-kitty-virtual-placement placement-id))
  (unless (exact-positive-integer? columns)
    (error 'format-kitty-virtual-placement "columns must be positive"))
  (unless (exact-positive-integer? rows)
    (error 'format-kitty-virtual-placement "rows must be positive"))
  (define ctl
    (string-join
     (append
      (list "a=p" "U=1" (format "i=~a" image-id))
      (if (and placement-id (positive? placement-id))
          (list (format "p=~a" placement-id))
          '())
      (list (format "c=~a" columns) (format "r=~a" rows) "C=1")
      (quiet-control quiet?))
     ","))
  (format-kitty-command ctl))

;; 删除 placement，但保留图片数据（小写 d=i）。
(define (format-kitty-delete-placement image-id
                                       #:placement-id [placement-id #f])
  (unless (and (exact-integer? image-id) (<= 1 image-id #xFFFFFFFF))
    (error 'format-kitty-delete-placement
           "image id must be in 1..4294967295, got ~a" image-id))
  (when placement-id (check-placement-id 'format-kitty-delete-placement placement-id))
  (format-kitty-command
   (string-join
    (append (list "a=d" "d=i" (format "i=~a" image-id))
            (if (and placement-id (positive? placement-id))
                (list (format "p=~a" placement-id))
                '()))
    ",")))

(define format-kitty-feature-query
  #"\e_Ga=q,i=31,e=T,U=1\e\\")

(define (kitty-unicode-feature-reply? raw)
  (and (bytes? raw)
       (let ([s (bytes->string/latin-1 raw)])
         (and (regexp-match? #px"e=T" s)
              (regexp-match? #px"U=1" s)))))

(define (color-mode->limit mode)
  (case mode
    [(truecolor) #xFFFFFF]
    [(256 16) #xFF]
    [else (error 'format-kitty-unicode-placeholder
                 "color mode must be 'truecolor, '256 or '16, got ~a" mode)]))

(define (sgr-id-color mode prefix id)
  (case mode
    [(truecolor)
     (format "~a;2;~a;~a;~a" prefix
             (bitwise-and #xFF (arithmetic-shift id -16))
             (bitwise-and #xFF (arithmetic-shift id -8))
             (bitwise-and #xFF id))]
    [(256 16)
     (format "~a;5;~a" prefix (bitwise-and #xFF id))]))

(define (background-sgr bg)
  (cond
    [(not bg) #f]
    [(and (list? bg) (= 3 (length bg)) (andmap byte? bg))
     (format "48;2;~a;~a;~a" (car bg) (cadr bg) (caddr bg))]
    [(byte? bg) (format "48;5;~a" bg)]
    [else (error 'format-kitty-unicode-placeholder
                 "background must be #f, a byte or (r g b), got ~a" bg)]))

;; 生成占位文本。row/col 是 1-based 屏幕坐标；省略时由调用方自己定位。
;; 每个 cell = U+10EEEE + row diacritic + column diacritic + [msb diacritic]。
(define (format-kitty-unicode-placeholder image-id placement-id rows columns
                                          #:row [row #f]
                                          #:col [col #f]
                                          #:color-mode [color-mode 'truecolor]
                                          #:background [background #f])
  (unless (and (exact-integer? image-id) (<= 1 image-id #xFFFFFFFF))
    (error 'format-kitty-unicode-placeholder
           "image id must be in 1..4294967295, got ~a" image-id))
  (define limit (color-mode->limit color-mode))
  (when (> image-id limit)
    (error 'format-kitty-unicode-placeholder
           "image id ~a does not fit color mode ~a" image-id color-mode))
  (when placement-id
    (check-placement-id 'format-kitty-unicode-placeholder placement-id)
    (when (> placement-id limit)
      (error 'format-kitty-unicode-placeholder
             "placement id ~a does not fit color mode ~a" placement-id color-mode)))
  (unless (and (exact-positive-integer? rows)
               (<= rows (vector-length kitty-placeholder-diacritics)))
    (error 'format-kitty-unicode-placeholder
           "rows must be in 1..~a" (vector-length kitty-placeholder-diacritics)))
  (unless (and (exact-positive-integer? columns)
               (<= columns (vector-length kitty-placeholder-diacritics)))
    (error 'format-kitty-unicode-placeholder
           "columns must be in 1..~a" (vector-length kitty-placeholder-diacritics)))
  (unless (or (and row col) (and (not row) (not col)))
    (error 'format-kitty-unicode-placeholder "row and col must be given together"))
  (define fg (sgr-id-color color-mode "38" image-id))
  (define ul (and placement-id (sgr-id-color color-mode "58" placement-id)))
  (define bg (and background (background-sgr background)))
  (define sgr (string-join (filter values (list fg ul bg)) ";"))
  (define msb (arithmetic-shift image-id -24))
  (define msb-str
    (if (> msb 0) (string (kitty-placeholder-diacritic msb)) ""))
  (define out (open-output-string))
  (write-string "\e[" out)
  (write-string sgr out)
  (write-string "m" out)
  (for ([r (in-range rows)])
    (when (and row col)
      (write-string (format "\e[~a;~aH" (+ row r) col) out))
    (for ([c (in-range columns)])
      (write-string kitty-placeholder-char out)
      (write-char (kitty-placeholder-diacritic r) out)
      (write-char (kitty-placeholder-diacritic c) out)
      (write-string msb-str out)))
  (write-string "\e[0m" out)
  (string->bytes/utf-8 (get-output-string out)))
