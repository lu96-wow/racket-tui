# tui 教程：从零写一个终端 UI

lu96-wow

这份教程按顺序介绍最常用的 `tui` 用法：先画字符，再控制光标和颜色，然后处理输入， 最后组合成一个小应用。示例都用 **Esc**
退出。完整 API 见包文档 `index.scrbl`， 更多示例见 `demo/`。

**平台：** `tui` 只支持 Linux 和 Android/Termux。非 Linux 环境可以用 `tui/char`
做无终端预览（见 继续学习）。

## 1. 准备

安装：

`raco pkg install tui`

或从 GitHub 安装：

`raco pkg install https://github.com/lu96-wow/racket-tui.git`

开发时可以在仓库根目录链接安装：

`raco pkg install --link`

运行教程示例：

`racket cursor/examples/01-hello.rkt`

示例在真实终端里运行，不要重定向输出。

## 2. 第一步：Hello, TUI

```racket
#lang racket                                               
                                                           
(require tui)                                              
                                                           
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
   (put-at 7 5 "Press Esc to quit.")                       
   (wait-for-escape)))                                     
```

几个要点：

* `with-tui` 负责进入和退出 TUI 模式；退出时自动恢复终端。

* `cursor-hide` 隐藏光标，`screen-clear` 清屏。

* `put-at` 在 `(row col)` 位置写文本。坐标从 1 开始，左上角是 `(1 1)`。

* `put-rgb-fg-at` 是带位置的颜色输出；颜色函数通常都有 `-at` 和 `-at!` 变体。

* `wait-for-escape` 用 `read-event` 等待 Esc；第 输入 节会正式介绍输入。

不要用 `exit` 退出 TUI；它会跳过清理。用 `with-tui` 加事件循环或上面的 等待循环。

## 3. 坐标与光标

```racket
#lang racket                                                   
                                                               
(require tui)                                                  
                                                               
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
                                                               
   (put-at 2 3 "Columns 1..6:")                                
   (for ([c (in-range 6)])                                     
     (put-at 2 (+ 10 (* c 3)) (format "~a" (add1 c))))         
                                                               
   (put-at 4 3 "A")                                            
   (put-at 6 10 "B")                                           
   (put-at 8 7 "C")                                            
                                                               
   (put-at 10 3 "put-at leaves the cursor position alone")     
   (put-at! 12 3 "put-at! updates the cursor position")        
   (put-at 14 3 (format "cursor = (~a, ~a)"                    
                        current-cursor-row current-cursor-col))
                                                               
   (cursor-move 16 3)                                          
   (cursor-right 4)                                            
   (cursor-down 1)                                             
   (put-at 18 3 "Press Esc to quit.")                          
   (wait-for-escape)))                                         
```

`put-at` 和 `put-at!` 都按绝对坐标写字符，区别是：

* `put-at` 不改变跟踪光标位置，适合刷新固定位置。

* `put-at!` 会把跟踪光标移动到写入位置。

相关函数：

**用途** **函数**                                                              
读取光标   `current-cursor-row` `current-cursor-col` `get-cursor`              
移动光标   `cursor-move` `cursor-up` `cursor-down` `cursor-left` `cursor-right`
       `cursor-home`                                                       
保存/恢复  `put-cursor-save` `put-cursor-restore`                              

注意：`put-string` 和 `put-at` 不会自动推进跟踪光标。混用“打印文本”和 “相对移动”时，先用 `cursor-move`
或 `set-cursor!` 明确位置。

## 4. 颜色

```racket
#lang racket                                                           
                                                                       
(require tui)                                                          
                                                                       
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
                                                                       
   (put-at 2 3 "16 colors:")                                           
   (for ([i (in-range 16)])                                            
     (put-at 3 (+ 3 (* i 4)) (put-fg i "██")))                         
                                                                       
   (put-at 5 3 "256 colors:")                                          
   (for ([i (in-range 8)] [c (in-list '(16 45 46 51 196 201 226 244))])
     (put-at 6 (+ 3 (* i 7)) (put-256-fg c "███")))                    
                                                                       
   (put-at 8 3 "RGB:")                                                 
   (put-at 9 3 (put-rgb-fg 255 80 80 "███"))                           
   (put-at 9 8 (put-rgb-fg 255 200 0 "███"))                           
   (put-at 9 13 (put-rgb-fg 80 220 120 "███"))                         
   (put-at 9 18 (put-rgb-fg 80 180 255 "███"))                         
                                                                       
   (put-at 11 3 "Attributes:")                                         
   (put-fg-base 1) (put-bold) (put-string "bold red") (put-reset)      
   (put-string "  ")                                                   
   (put-rgb-fg-base 80 200 255) (put-underline)                        
   (put-string "blue underline") (put-reset)                           
                                                                       
   (put-at 13 3 "Press Esc to quit.")                                  
   (wait-for-escape)))                                                 
```

三档颜色：

**档位** **前景/背景**                                 **例子**                           
16 色   `put-fg` `put-bg`                         `(put-fg 1 "red")`               
256 色  `put-256-fg` `put-256-bg`                 `(put-256-fg 46 "green")`        
RGB    `put-rgb-fg` `put-rgb-bg` `put-rgb-fg-bg` `(put-rgb-fg 255 128 0 "orange")`

带内容的函数会在内容后自动 reset。需要连续设置时，用 `-base` 形式再调用 `put-reset`：

```racket
(put-fg-base 1)        
(put-bold)             
(put-string "red bold")
(put-reset)            
```

大多数颜色函数都有 `-at`（不移动跟踪光标）和 `-at!`（更新跟踪光标）版本， 例如
`put-fg-at`、`put-256-fg-at`、`put-rgb-fg-at`。

## 5. 一次画一帧

逐个调用 `put-` 也能用，但一帧通常包含很多内容。更常见的写法是用 `format-` 生成字节，再一次性写出：

```racket
(put-format-bytes                   
 (format-screen-clear)              
 (format-cursor-move 2 3)           
 (format-rgb-fg 255 128 0 "status"))
```

`put-*` 和 `format-*` 参数通常相同：`put-at` 对应 `format-content-at`，`put-rgb-fg`
对应 `format-rgb-fg`。 `put-format-bytes` 只是把多个部分拼起来再输出。

样式可以把颜色和属性命名，反复使用：

```racket
(style-define! 'app-title (color-fg* 45 6) attr-bold)
(style-define! 'app-muted (color-fg* 244 8))         
                                                     
(put-styled 'app-title "My App")                     
(put-styled-at 3 3 'app-muted "secondary text")      
```

`color-fg*` 同时指定 256 色和 16 色版本。库也内置了 `title`、
`subtitle`、`error`、`warning`、`info`、 `success`、`status-bar` 等样式，可以直接用于
`put-styled`。

```racket
#lang racket                                         
                                                     
(require tui)                                        
                                                     
(style-define! 'app-title (color-fg* 45 6) attr-bold)
(style-define! 'app-ok (color-fg* 46 2) attr-bold)   
(style-define! 'app-muted (color-fg* 244 8))         
                                                     
(define (wait-for-escape)                            
  (let loop ()                                       
    (define ev (read-event))                         
    (unless (and (key-event? ev)                     
                 (eqv? (key-event-key ev) 'escape))  
      (loop))))                                      
                                                     
(with-tui                                            
 (λ ()                                               
   (cursor-hide)                                     
   (put-format-bytes                                 
    format-screen-clear                              
    (format-cursor-move 2 3)                         
    (format-styled 'app-title "Frame and styles")    
    (format-cursor-move 4 3)                         
    (format-styled 'app-ok "OK   ")                  
    (format-styled 'app-muted "connected")           
    (format-cursor-move 6 3)                         
    (format-styled 'error "ERROR ")                  
    (format-styled 'app-muted "something failed")    
    (format-cursor-move 8 3)                         
    "Press Esc to quit.")                            
   (wait-for-escape)))                               
```

相关函数：`format-styled` / `put-styled` 用于命名样式； `style->bytes`
可以预先取出样式字节；`use-256color!` / `use-16color!` 可以手动切换色深。

## 6. 输入

`read-event` 返回一个事件。常见类型：

**事件**         **内容**                                                        
`key-event`    按键：@racket\[key\] 是字符或 @racket\['up\] 等符号，@racket\[mods\] 是修饰键
`paste-event`  粘贴：原始字节和文本                                                    
`mouse-event`  鼠标：动作、按钮、坐标                                                   
`resize-event` 窗口大小：行列数                                                      

修饰键用 `mods-ctrl?`、`mods-alt?`、`mods-shift?` 读取。

应用通常不需要手写 `match`，用 `build-input` 更直接：

```racket
(define handler                        
  (build-input                         
   #:text (λ (s) (insert-text s))      
   #:enter (λ () (submit!))            
   #:backspace (λ () (delete-back!))   
   #:up (λ () (move-up!))              
   #:escape (λ () (set! running? #f))))
```

`#:text` 接收可打印字符和粘贴文本；`#:enter`、`#:up` 等是无修饰键的 快捷回调；其余的键走 `#:key`。配合
`loop-input/stop` 就能跑事件循环：

`(loop-input/stop` `(not` `running?)` `handler)`

下面是一个简单输入框：

```racket
#lang racket                                                                   
                                                                               
(require tui                                                                   
         racket/list                                                           
         racket/string)                                                        
                                                                               
(define text "")                                                               
(define submitted '())                                                         
(define running? #t)                                                           
                                                                               
(define (draw)                                                                 
  (define parts                                                                
    (append                                                                    
     (list                                                                     
      format-screen-clear                                                      
      (format-cursor-move 2 3)                                                 
      (format-styled 'title "Input")                                           
      (format-cursor-move 4 3)                                                 
      (format-styled 'heading "Current:")                                      
      (format-cursor-move 5 3)                                                 
      (format-styled 'input-focus (string-append "> " text " ▌"))              
      (format-cursor-move 7 3)                                                 
      (format-styled 'heading "Submitted:"))                                   
     (for/list ([line (in-list submitted)] [i (in-naturals)])                  
       (bytes-append                                                           
        (format-cursor-move (+ 8 i) 3)                                         
        (format-styled 'list-item (format "~a. ~a" (add1 i) line))))           
     (list                                                                     
      (format-cursor-move 16 3)                                                
      (format-styled 'info "Enter submit · Backspace delete · Esc quit"))))    
  (put-bytes (apply bytes-append parts)))                                      
                                                                               
(define handler                                                                
  (build-input                                                                 
   #:text (λ (s) (set! text (string-append text s)))                           
   #:backspace (λ ()                                                           
                 (when (positive? (string-length text))                        
                   (set! text (substring text 0 (sub1 (string-length text))))))
   #:enter (λ ()                                                               
             (unless (string=? text "")                                        
               (set! submitted (cons text submitted))                          
               (set! text "")))                                                
   #:escape (λ () (set! running? #f))))                                        
                                                                               
(define (handle ev)                                                            
  (handler ev)                                                                 
  (draw))                                                                      
                                                                               
(with-tui                                                                      
 (λ ()                                                                         
   (cursor-hide)                                                               
   (draw)                                                                      
   (loop-input/stop (not running?) handle)))                                   
```

**为什么 Esc 不会进入文本？** Esc 是命名键 `'escape`，由 `#:escape` 处理；只有可打印字符才走
`#:text`。这也是交互式输入统一用 Esc 退出的原因。

## 7. 鼠标、粘贴与窗口尺寸

窗口尺寸：

```racket
(let-values ([(rows cols) (get-window-size)])
  (when rows                                 
    (printf "~a x ~a\n" rows cols)))         
```

窗口变化时会收到 `resize-event`。鼠标和粘贴在终端支持时自动启用，不需要额外开关。 鼠标事件的动作是
`'press`、`'release`、`'move` 或 `'scroll`， 坐标与 `put-at` 一样从 1 开始。粘贴内容会作为
`paste-event` 到达； 如果没有 `#:paste` 回调，`build-input` 会把它交给 `#:text`。

```racket
#lang racket                                                               
                                                                           
(require tui                                                               
         racket/string)                                                    
                                                                           
(define rows 24)                                                           
(define cols 80)                                                           
(define last-event "(none)")                                               
(define running? #t)                                                       
                                                                           
(define (clip s n)                                                         
  (if (> (string-length s) n)                                              
      (string-append (substring s 0 n) "…")                                
      s))                                                                  
                                                                           
(define (read-size!)                                                       
  (define-values (r c) (get-window-size))                                  
  (when (and r c)                                                          
    (set! rows r)                                                          
    (set! cols c)))                                                        
                                                                           
(define (draw)                                                             
  (put-format-bytes                                                        
   format-screen-clear                                                     
   (format-cursor-move 2 3)                                                
   (format-styled 'title "Mouse / paste / resize")                         
   (format-cursor-move 4 3)                                                
   (format-styled 'heading "Last event:")                                  
   (format-cursor-move 5 3)                                                
   (format-styled 'success (clip last-event 50))                           
   (format-cursor-move 7 3)                                                
   (format-styled 'heading "Window:")                                      
   (format-content (format "~a rows x ~a columns" rows cols))              
   (format-cursor-move 10 3)                                               
   (format-styled 'info "Click, scroll, paste, resize; Esc quit")))        
                                                                           
(define handler                                                            
  (build-input                                                             
   #:mouse (λ (action button x y mods)                                     
             (set! last-event                                              
                   (format "mouse ~a button=~a at (~a, ~a)"                
                           action button x y)))                            
   #:resize (λ (r c)                                                       
              (set! rows r)                                                
              (set! cols c)                                                
              (set! last-event (format "resize ~a x ~a" r c)))             
   #:paste (λ (bs)                                                         
             (set! last-event (format "paste ~a bytes" (bytes-length bs))))
   #:text (λ (s)                                                           
            (set! last-event (format "text ~s" (clip s 40))))              
   #:escape (λ () (set! running? #f))))                                    
                                                                           
(define (handle ev)                                                        
  (handler ev)                                                             
  (draw))                                                                  
                                                                           
(with-tui                                                                  
 (λ ()                                                                     
   (cursor-hide)                                                           
   (read-size!)                                                            
   (draw)                                                                  
   (loop-input/stop (not running?) handle)))                               
```

列表类 UI 还可以用 `scroll-region`、`scroll-up`、`scroll-down` 做 整行滚动；滚轮事件会以
`'scroll` 动作到达 `#:mouse`。

## 8. 组合成应用

把前面几节组合起来，就能写一个画板：

* 状态：光标位置、已画的点、当前颜色。

* 更新：方向键移动，Space/鼠标左键画点，滚轮换色，c 清空，Esc 退出。

* 渲染：每次事件后重画整帧；resize 时更新尺寸并限制光标范围。

核心结构：

```racket
(define (update! ev) ...)               
(define (draw) ...)                     
(define (handle ev) (update! ev) (draw))
(loop-input/stop (not running?) handle) 
```

完整代码在 `cursor/examples/07-paint.rkt`。关键输入处理如下：

```racket
(build-input                                                       
 #:up    (λ () (move! -1 0))                                       
 #:down  (λ () (move! 1 0))                                        
 #:left  (λ () (move! 0 -1))                                       
 #:right (λ () (move! 0 1))                                        
 #:space (λ () (toggle! cursor-row cursor-col))                    
 #:text  (λ (s) (when (string=? s "c") (hash-clear! marks)))       
 #:escape (λ () (set! running? #f))                                
 #:mouse (λ (action button x y mods)                               
           (case action                                            
             [(press) (when (eq? button 'left) (toggle! y x))]     
             [(scroll) (cycle-color! (if (eq? button 'up) 1 -1))]))
 #:resize (λ (r c) (set! rows r) (set! cols c) (clamp!)))          
```

可以继续练习：

* 给画板加撤销/重做。

* 加一个文本输入框，复用 `#:text` / `#:backspace` / `#:enter`。

* 把 `draw` 改成 `(render state) -> bytes` 的纯函数，方便复用。

## 9. 继续学习

- **无终端预览：** `tui/char` 提供同名输出 API，但画到内存字符网格。   `char-frame`
可以读回纯文本，适合没有 TTY 的环境。示例：   `cursor/examples/08-char-preview.rkt`。

- **滚动：** `scroll-region` / `scroll-up` / `scroll-down` /
`line-insert` / `line-delete` 用于整行滚动。

- **kitty 后端：** `tui/kitty` 在 `tui` 之上提供 kitty 键盘协议和图像输出。   用
`with-kitty` 启动；示例见 `cursor/examples/09-kitty.rkt`。

- **API 参考：** 包文档 `index.scrbl` 列出所有函数和参数；`demo/` 有更多完整示例。

**需求** **常用 API**                                  
画文本    `put-at` `put-string` `put-rgb-fg`          
画一帧    `format-*` `put-format-bytes`               
光标     `cursor-move` `put-at!` `current-cursor-row`
样式     `style-define!` `put-styled` `format-styled`
输入     `read-event` `build-input` `loop-input/stop`
鼠标/尺寸  `get-window-size` `#:mouse` `#:resize`

---

## 构建与双语版本

- 英文版（用于 Racket 官方网页）：`cursor/index.scrbl`，已加入 `info.rkt` 的
  `scribblings`（`multi-page`，文档名为 `tutorial`）
- 英文示例：`cursor/examples/en/`
- API 参考拆分：`index.scrbl`（base）、`char.scrbl`（tui/char）、`kitty.scrbl`（tui/kitty）
- 中文版源码：`cursor/index.zh.scrbl`
- 中文示例：`cursor/examples/`
- 本 README 是中文版，供 GitHub 阅读。

一次构建英文和中文 HTML：

```bash
./cursor/build.sh
```

也可以单独构建英文 HTML：

```bash
raco scribble --htmls --dest cursor/build cursor/index.scrbl
```

构建中文 HTML 或 Markdown：

```bash
raco scribble --htmls --dest cursor/build-zh cursor/index.zh.scrbl
raco scribble --markdown --dest cursor/build-zh cursor/index.zh.scrbl
```
