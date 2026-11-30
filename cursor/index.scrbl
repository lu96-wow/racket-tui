#lang scribble/manual

@(require scribble/manual)

@title{tui Tutorial: Build a Terminal UI from Scratch}
@author["lu96-wow"]

This tutorial introduces the most common @tt{tui} APIs in order: draw text, control the
cursor and colors, handle input, and finally build a small application. Every interactive
example exits with @bold{Esc}. For the complete API, see the package manual @tt{index.scrbl};
for more examples, see @tt{demo/}.

@bold{Platform:} @tt{tui} supports Linux and Android/Termux only. On other platforms, use
@tt{tui/char} for a headless preview (see @secref["next"]).

@table-of-contents[]

@section[#:tag "setup"]{Setup}

Install:

@verbatim|{
raco pkg install tui
}|

Or install from GitHub:

@verbatim|{
raco pkg install https://github.com/lu96-wow/racket-tui.git
}|

For development, link the checkout:

@verbatim|{
raco pkg install --link
}|

Run a tutorial example:

@verbatim|{
racket cursor/examples/en/01-hello.rkt
}|

Run examples in a real terminal, not with redirected output.

@section[#:tag "hello"]{First Step: Hello, TUI}

@codeblock|{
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
}|

Key points:

@itemize[
  @item{@racket[with-tui] enters and leaves TUI mode, restoring the terminal on exit.}
  @item{@racket[cursor-hide] hides the cursor; @racket[screen-clear] clears the screen.}
  @item{@racket[put-at] writes text at @racket[(row col)]. Coordinates start at 1; the
  top-left cell is @racket[(1 1)].}
  @item{@racket[put-rgb-fg-at] writes colored text at a position. Most color functions have
  @tt{-at} and @tt{-at!} variants.}
  @item{@racket[wait-for-escape] waits for Esc with @racket[read-event]; @secref["input"]
  introduces input properly.}
]

Do not quit with @racket[exit]; it skips cleanup. Use @racket[with-tui] and an event loop,
or the small waiting loop above.

@section[#:tag "cursor"]{Coordinates and the Cursor}

@codeblock|{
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
}|

@racket[put-at] and @racket[put-at!] both write at an absolute position. The difference is
the tracked cursor:

@itemize[
  @item{@racket[put-at] leaves the tracked cursor unchanged, which is useful for refreshing
  a fixed position.}
  @item{@racket[put-at!] moves the tracked cursor to the written position.}
]

Related functions:

@tabular[#:sep @hspace[1]
         (list (list @bold{Purpose} @bold{Functions})
               (list "read the cursor" @elem{@racket[current-cursor-row] @racket[current-cursor-col] @racket[get-cursor]})
               (list "move the cursor" @elem{@racket[cursor-move] @racket[cursor-up] @racket[cursor-down] @racket[cursor-left] @racket[cursor-right] @racket[cursor-home]})
               (list "save/restore" @elem{@racket[put-cursor-save] @racket[put-cursor-restore]}) )]

Note: @racket[put-string] and @racket[put-at] do not advance the tracked cursor. When you mix
printing and relative movement, position explicitly with @racket[cursor-move] or
@racket[set-cursor!] first.

@section[#:tag "colors"]{Colors}

@codeblock|{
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
}|

The three color tiers:

@tabular[#:sep @hspace[1]
         (list (list @bold{Tier} @bold{Foreground/background} @bold{Example})
               (list "16 colors" @elem{@racket[put-fg] @racket[put-bg]} @racket[(put-fg 1 "red")])
               (list "256 colors" @elem{@racket[put-256-fg] @racket[put-256-bg]} @racket[(put-256-fg 46 "green")])
               (list "RGB" @elem{@racket[put-rgb-fg] @racket[put-rgb-bg] @racket[put-rgb-fg-bg]} @racket[(put-rgb-fg 255 128 0 "orange")]) )]

Functions that take content reset after the content. To set several styles in a row, use the
@tt{-base} forms and finish with @racket[put-reset]:

@racketblock[
(put-fg-base 1)
(put-bold)
(put-string "red bold")
(put-reset)
]

Most color functions also have @tt{-at} (does not move the tracked cursor) and @tt{-at!}
(updates the tracked cursor) variants, such as @racket[put-fg-at],
@racket[put-256-fg-at], and @racket[put-rgb-fg-at].

@section[#:tag "frames"]{Draw a Frame}

Calling one @tt{put-} function at a time works, but a frame usually has many parts. A common
pattern is to build the bytes with @tt{format-} and write them at once:

@racketblock[
(put-format-bytes
 (format-screen-clear)
 (format-cursor-move 2 3)
 (format-rgb-fg 255 128 0 "status"))
]

@tt{put-*} and @tt{format-*} usually take the same arguments: @racket[put-at] corresponds to
@racket[format-content-at], and @racket[put-rgb-fg] corresponds to @racket[format-rgb-fg].
@racket[put-format-bytes] simply joins the parts and writes them.

Styles give colors and attributes a name so they can be reused:

@racketblock[
(style-define! 'app-title (color-fg* 45 6) attr-bold)
(style-define! 'app-muted (color-fg* 244 8))

(put-styled 'app-title "My App")
(put-styled-at 3 3 'app-muted "secondary text")
]

@racket[color-fg*] provides both a 256-color and a 16-color value. The library also provides
built-in styles such as @racket[title], @racket[subtitle], @racket[error], @racket[warning],
@racket[info], @racket[success], and @racket[status-bar], ready for @racket[put-styled].

@codeblock|{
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
}|

Related functions: @racket[format-styled] / @racket[put-styled] for named styles;
@racket[style->bytes] to get the style bytes; @racket[use-256color!] / @racket[use-16color!]
to switch color depth manually.

@section[#:tag "input"]{Input}

@racket[read-event] returns an event. The common types are:

@tabular[#:sep @hspace[1]
         (list (list @bold{Event} @bold{Contents})
               (list @racket[key-event] "a key: @racket[key] is a character or a symbol such as @racket['up], and @racket[mods] holds modifiers")
               (list @racket[paste-event] "paste: raw bytes and text")
               (list @racket[mouse-event] "mouse: action, button, and coordinates")
               (list @racket[resize-event] "window size: rows and columns") )]

Read modifiers with @racket[mods-ctrl?], @racket[mods-alt?], and @racket[mods-shift?].

Applications rarely need to write @racket[match] by hand; @racket[build-input] is simpler:

@racketblock[
(define handler
  (build-input
   #:text (λ (s) (insert-text s))
   #:enter (λ () (submit!))
   #:backspace (λ () (delete-back!))
   #:up (λ () (move-up!))
   #:escape (λ () (set! running? #f))))
]

@racket[#:text] receives printable characters and pasted text; @racket[#:enter],
@racket[#:up], and similar keywords are shortcuts for unmodified keys; everything else goes
to @racket[#:key]. Use @racket[loop-input/stop] for the event loop:

@racketblock[
(loop-input/stop (not running?) handler)
]

Here is a small input box:

@codeblock|{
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
}|

@bold{Why doesn't Esc end up in the text?} Esc is the named key @racket['escape] and is
handled by @racket[#:escape]; only printable characters go to @racket[#:text]. This is why
interactive input consistently uses Esc to quit.

@section[#:tag "mouse"]{Mouse, Paste, and Window Size}

Window size:

@racketblock[
(let-values ([(rows cols) (get-window-size)])
  (when rows
    (printf "~a x ~a\n" rows cols)))
]

A @racket[resize-event] arrives when the window changes. Mouse and paste are enabled
automatically when the terminal supports them; no extra switch is needed. Mouse actions are
@racket['press], @racket['release], @racket['move], or @racket['scroll], and coordinates
start at 1 like @racket[put-at]. Pasted content arrives as a @racket[paste-event]; without a
@racket[#:paste] callback, @racket[build-input] passes it to @racket[#:text].

@codeblock|{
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
}|

For list-like UIs, @racket[scroll-region], @racket[scroll-up], and @racket[scroll-down]
scroll whole lines. Wheel events arrive at @racket[#:mouse] with the @racket['scroll] action.

@section[#:tag "app"]{Putting It Together}

Combine the previous sections to build a paint app:

@itemize[
  @item{State: cursor position, painted cells, current color.}
  @item{Update: arrow keys move, Space/left click paints, wheel changes color, c clears,
  Esc quits.}
  @item{Render: redraw the whole frame after each event; on resize, update the size and clamp
  the cursor.}
]

The core structure:

@racketblock[
(define (update! ev) ...)     ; modify state
(define (draw) ...)           ; draw one frame with put-format-bytes
(define (handle ev) (update! ev) (draw))
(loop-input/stop (not running?) handle)
]

The complete code is in @tt{cursor/examples/en/07-paint.rkt}. The key input handling looks
like this:

@racketblock[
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
]

Exercises:

@itemize[
  @item{Add undo/redo to the paint app.}
  @item{Add a text input using @racket[#:text] / @racket[#:backspace] / @racket[#:enter].}
  @item{Make @racket[draw] a pure @racket[(render state) -> bytes] function so it can be reused.}
]

@section[#:tag "next"]{Next Steps}

- @bold{Headless preview:} @tt{tui/char} provides the same output API but draws to an
  in-memory character grid. @racket[char-frame] reads it back as plain text, which is useful
  without a TTY. See @tt{cursor/examples/en/08-char-preview.rkt}.

- @bold{Scrolling:} @racket[scroll-region] / @racket[scroll-up] / @racket[scroll-down] /
  @racket[line-insert] / @racket[line-delete] scroll whole lines.

- @bold{kitty backend:} @tt{tui/kitty} adds the kitty keyboard protocol and image output on
  top of @tt{tui}. Start it with @racket[with-kitty]; see
  @tt{cursor/examples/en/09-kitty.rkt}.

- @bold{API reference:} the package manual @tt{index.scrbl} lists all functions and arguments;
  @tt{demo/} has more complete examples.

@tabular[#:sep @hspace[1]
         (list (list @bold{Task} @bold{Common APIs})
               (list "draw text" @elem{@racket[put-at] @racket[put-string] @racket[put-rgb-fg]})
               (list "draw a frame" @elem{@tt{format-*} @racket[put-format-bytes]})
               (list "cursor" @elem{@racket[cursor-move] @racket[put-at!] @racket[current-cursor-row]})
               (list "styles" @elem{@racket[style-define!] @racket[put-styled] @racket[format-styled]})
               (list "input" @elem{@racket[read-event] @racket[build-input] @racket[loop-input/stop]})
               (list "mouse/size" @elem{@racket[get-window-size] @racket[#:mouse] @racket[#:resize]}) )]
