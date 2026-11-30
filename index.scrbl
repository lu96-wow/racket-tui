#lang scribble/manual

@(require (for-label "main.rkt"
                     "base-kitty/event.rkt"
                     "base-kitty/key-parse.rkt"
                     "base-kitty/tui.rkt"
                     "base-kitty/graphics.rkt"
                     "base-kitty/output.rkt"
                     "base-kitty/keys.rkt"))

@title{tui: Terminal UI for Racket}
@author["lu96-wow"]

@defmodule[tui #:use-sources ("base/tui.rkt"
                             "base/terminal/base.rkt"
                             "base/terminal/resize.rkt"
                             "base/terminal/platform.rkt"
                             "base/terminal/cursor-state.rkt"
                             "base/terminal/config.rkt"
                             "base/terminal/features.rkt"
                             "base/terminal/probe.rkt"
                             "base/terminal/feature-plan.rkt"
                             "base/terminal/session.rkt"
                             "base/ansi/ansi-var.rkt"
                             "base/ansi/ansi-format.rkt"
                             "base/ansi/input-var.rkt"
                             "base/io/input.rkt"
                             "base/io/event.rkt"
                             "base/io/build-input.rkt"
                             "base/io/output.rkt"
                             "base/io/output-color.rkt"
                             "base/io/color-policy.rkt"
                             "base/io/output-styles.rkt")]

A small terminal UI library for Linux and Android/Termux: raw-mode terminal
control, mouse and true-color support, bracketed paste, and window-resize
events.

@bold{Linux / Android (Termux).} This library binds directly to Linux @tt{termios},
@tt{signalfd} and @tt{ioctl}. Loading @racketmodname[tui] on other operating
systems raises an error, because the FFI symbols do not exist. Only
@tt{xterm} / @tt{qterminal} have been tested.

@table-of-contents[]

@section{Installation}

Install from the package index:

@verbatim{
raco pkg install tui
}

or directly from GitHub:

@verbatim{
raco pkg install https://github.com/lu96-wow/racket-tui.git
}

@section{Quick Start}

@racketblock[
(require tui)

(with-tui
 (λ ()
   (screen-clear)
   (cursor-hide)
   (put-rgb-fg 255 100 0 "Hello TUI!")
   (put-at 5 10 "Direct output")
   (sleep 2)))
]

@section{API Conventions}

The whole API follows two naming tables (prefix, suffix) and three rules
(@tt{put}/@tt{format} symmetry, argument order, three color tiers). Once these
are known, most function names and signatures can be derived without looking
them up.

@subsection{Prefix: behavior}

@tabular[#:sep @hspace[1]
         (list (list @bold{Prefix} @bold{Meaning} @bold{Example})
               (list @racket[put-] "Immediate terminal output (flushes by default)" @racket[put-string])
               (list @racket[format-] "Return bytes without outputting; batch with @racket[put-bytes]" @racket[format-cursor-move])
               (list @elem{@racket[cursor-] @racket[screen-] @racket[line-] @racket[buffer-]} "Cursor / screen / line / alt-buffer operations (immediate)" @racket[cursor-move])
               (list @racket[clr-] "16-color foreground constructor (shorthand for @racket[(color-fg n)])" @racket[clr-red])
               (list @racket[bclr-] "16-color background constructor" @racket[bclr-blue])
               (list @racket[attr-] "SGR attribute constructor (thunk that emits the escape sequence)" @racket[attr-bold])
               (list @elem{@racket[color-] @racket[color256-] @racket[color-rgb-]} "Color constructors (thunks, for @racket[style-define!])" @racket[color256-fg])
               (list @racket[style-] "Style system" @racket[style-define!])
               (list @racket[event-] "Input-event predicates and accessors" @racket[event-key?])
               (list @racket[current-] "Parameters or tracked cursor variables" @racket[current-cursor-row]))]

@subsection{Suffix: side effects}

@tabular[#:sep @hspace[1]
         (list (list @bold{Suffix} @bold{Meaning} @bold{Example})
               (list @racket[!] "Side effects: updates the tracked cursor / terminal mode" @racket[put-at!])
               (list @racket[?] "Predicate, returns boolean" @racket[terminal?])
               (list @racket[-at] "Positioned (@racket[row] @racket[col] first); DECSC/DECRC so the tracked cursor is untouched" @racket[put-fg-at])
               (list @racket[-at!] "Positioned and updates the tracked cursor" @racket[put-fg-at!])
               (list @racket[-base] "Escape sequence only: no content, no reset" @racket[put-fg-base]))]

@subsection{Rule 1: put / format symmetry}

Almost every capability has both a @tt{put-} form (immediate output) and a
@tt{format-} form (returns bytes), @bold{with identical arguments}:

@racketblock[
(put-fg 1 "x")                  ; = (put-bytes (format-fg 1 "x"))
(put-rgb-fg-at 1 1 255 0 0 "x") ; = (put-bytes (format-rgb-fg-at 1 1 255 0 0 "x"))
(put-cursor-save)               ; = (put-bytes format-cursor-save)
]

Exceptions (by design):

@itemize[
  @item{@racket[put-at] corresponds to @racket[format-content-at] (the
        @tt{-at} name is the content form).}
  @item{@racket[format-styled*] exists only in the @tt{format-} form, for
        batching where one trailing @racket[format-reset] is appended.}
  @item{Output entry points such as @racket[put] and @racket[put-bytes] have
        no @tt{format-} twin; @racket[format-content] does the conversion.}
]

@subsection{Rule 2: argument order}

@itemize[
  @item{The content @racket[v] (string / bytes / char / number) is always the
        @bold{last} argument.}
  @item{Positioned functions take @racket[row] @racket[col] @bold{first}.}
  @item{Color arguments come in the middle: @racket[n] for 16/256 colors;
        @racket[r g b] for RGB; @racket[fr fg fb br bg bb] (foreground then
        background) for foreground+background.}
]

@racketblock[
(put-rgb-fg-bg-at row col fr fg fb br bg bb v)  ; the full shape
]

@subsection{Rule 3: three color tiers are isomorphic}

The 16-color, 256-color and RGB tiers are same-named and same-shaped; only
the color argument differs (@racket[n] / @racket[n] / @racket[r g b]):

@racketblock[
(put-fg n v)           (put-256-fg n v)           (put-rgb-fg r g b v)
(put-fg-at r c n v)    (put-256-fg-at r c n v)    (put-rgb-fg-at r c r g b v)
(put-fg-base n)        (put-256-fg-base n)        (put-rgb-fg-base r g b)
]

Knowing any one tier, the other two can be derived.

@subsection{Standard API categories}

@tabular[#:sep @hspace[1]
         (list (list @bold{Category} @bold{Representative functions})
               (list "Lifecycle" @elem{@racket[with-tui] @racket[tui-init] @racket[enable-mouse!]})
               (list "Capabilities" @elem{@racket[current-features] @racket[features-of] @racket[probe-caps]})
               (list "Basic output" @elem{@racket[put] @racket[put-bytes] @racket[put-newline]})
               (list "Positioned output" @elem{@racket[put-at] @racket[put-at!]})
               (list "Cursor" @elem{@racket[cursor-move] @racket[put-cursor-save]})
               (list "Screen / line / buffer" @elem{@racket[screen-clear] @racket[line-clear] @racket[buffer-alt-enable]})
               (list "Scrolling" @elem{@racket[scroll-region] @racket[scroll-up] @racket[line-insert]})
               (list "Colors" @elem{@racket[put-fg] @racket[put-rgb-fg] @racket[put-256-fg]})
               (list "Styles" @elem{@racket[style-define!] @racket[put-styled] @racket[color-fg]})
               (list "Format (returns bytes)" @elem{@racket[format-fg] @racket[format-cursor-move]})
               (list "Input" @elem{@racket[read-event] (typed @racket[event?]) @racket[build-input] @racket[loop-input]; raw: @racket[read-event/raw] @racket[event-mouse?]})
               (list "Terminal" @elem{@racket[terminal?] @racket[enter-raw-mode!] @racket[get-window-size]})
               (list "Platform" @elem{@racket[android?] @racket[termux?] @racket[termux-home]})
               (list "Cursor tracking" @elem{@racket[current-cursor-row] @racket[set-cursor!] @racket[update-cursor!]})
               (list "Config constants" @elem{@racket[ESCDELAY] @racket[PASTE-MAX-BYTES]}))]

@section{Lifecycle}

All three @tt{with-tui} entry points are @emph{plain functions} taking a
thunk. They use @racket[dynamic-wind] internally, so the terminal is always
restored whether the body returns normally or raises an exception. Exceptions
from the body propagate outward; they are never swallowed.

@defproc[(with-tui [body (-> any)]) any]{
Probes terminal capabilities, enters raw mode with the alternate screen buffer,
enables the supported features (alternate screen, mouse, bracketed paste), runs
@racket[body], then restores the terminal (raw mode off, alt buffer disabled,
mouse and bracketed paste off, cursor shown, colors reset).
}

@defproc[(with-tui-nobuffer [body (-> any)]) any]{
Like @racket[with-tui], but stays in the main screen buffer (no alternate
buffer), so output is visible after the program exits.
}

@defproc[(with-tui-nobuffer-echo [body (-> any)]) any]{
Like @racket[with-tui-nobuffer], but keeps terminal echo enabled. Useful when
the terminal must display typed input while the program reads keys.
}

@defproc[(tui-init) void?]
Probes the terminal's capabilities, derives a conservative @racket[features]
value, and initializes the terminal in raw mode with the alternate screen
buffer. Features the terminal does not support are left off. Raises an error if
the current input port is not a terminal. If initialization fails partway,
already-changed terminal state is rolled back before the error is re-raised.

@defproc[(tui-exit) void?]
Restores the terminal to its pre-@racket[tui-init] state. Idempotent: each
cleanup step is defensive, so one failing step prints a warning without
stopping the remaining cleanup.

@defproc[(tui-init-no-buffer) void?]
@defproc[(tui-exit-no-buffer) void?]
Like @racket[tui-init] / @racket[tui-exit], but without the alternate screen
buffer.

@defproc[(tui-init-no-buffer-echo) void?]
@defproc[(tui-exit-no-buffer-echo) void?]
Like @racket[tui-init-no-buffer], but keeps terminal echo enabled.

@defproc[(enable-mouse!) void?]
Enables mouse event tracking (SGR mode).
@defproc[(disable-mouse!) void?]
Disables mouse event tracking.
@defproc[(enable-bracketed-paste!) void?]
Enables bracketed paste mode.
@defproc[(disable-bracketed-paste!) void?]
Disables bracketed paste mode.

@subsection{Capability detection}

Before enabling anything, @racket[tui-init] sends read-only queries to the
terminal (DA1/DA2, DECRQM, XTGETTCAP, OSC, XTWINOPS), assembles a capability
record, and derives a conservative @racket[features] value. Unsupported or
unknown capabilities are treated as off; @envvar{TERM} is never consulted.

@defproc[(probe-caps [#:in in input-port?]
                     [#:out out output-port?]
                     [#:profile profile symbol?]
                     [#:env env hash?]
                     [#:timeout timeout real?]
                     [#:idle idle real?]
                     [#:on-error on-error procedure?])
         any/c]{
Sends the @racket[profile] query set to @racket[out] and reads replies from
@racket[in], returning the assembled capability record. Must run after raw mode
is entered. Returns @racket[#f] on error (after calling @racket[on-error]), so
callers can fall back to conservative defaults.
}

@defstruct*[features ([color (or/c '16 '256 'truecolor)]
                      [mouse? boolean?]
                      [paste? boolean?]
                      [alt-screen? boolean?]
                      [kitty-keys? boolean?]
                      [sync? boolean?])]{
A conservative description of terminal support.
}

@defproc[(features-of [caps any/c]) features?]{
Derives @racket[features] from a capability record, treating unknown values as
unsupported (@racket['16] for color, @racket[#f] otherwise).
}

@defparam[current-features f features?]{
The features of the active session; set by @racket[tui-init] and restored by
@racket[tui-exit]. On @tt{tui/char} there is nothing to probe, so this stays
at @racket[default-features] except for the color tier.
}

@defthing[default-features features?]{
The most conservative feature set: 16 colors and every boolean capability off.
}

@margin-note{
Do not call @racket[(exit)] inside a @tt{with-tui} body: it terminates the
process without running cleanup, leaving the terminal in raw mode. Use a
@racket[running?] flag plus @racket[loop-input/stop] instead.
}

@section{Output}

All @tt{put-} functions write to the current output port immediately
(one flush per call) by default; use @racket[set-buffered-mode!] to batch.

@defproc[(put [v any/c]) void?]
Writes @racket[v] according to its type: a @racket[string?] is displayed, a
@racket[bytes?] is written as raw bytes, a @racket[char?] is written as a
character, and an @racket[integer?] in @racket[0]--@racket[255] is written as
a single byte. Values of any other type are ignored.

@defproc[(put-string [s string?]) void?]
@defproc[(put-bytes [bs bytes?]) void?]
@defproc[(put-byte [b byte?]) void?]
@defproc[(put-char [c char?]) void?]
@defproc[(put-newline) void?]
Prints the terminal newline (CRLF in raw mode, LF otherwise).

@defproc[(put-format-bytes [part bytes?] ...) void?]
Concatenates byte-string parts (typically values of @tt{format-} functions)
and writes them in one call.

@defproc[(format-newline) bytes?]
Returns the terminal newline as a byte string.

@defproc[(put-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
Prints @racket[v] at @racket[row]×@racket[col] without disturbing the tracked
cursor position (the terminal saves and restores the cursor).
@defproc[(put-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
Like @racket[put-at], but updates the tracked cursor position to
@racket[row]×@racket[col].

All coordinates in this manual are 1-based. @racket[0] is accepted and
treated as @racket[1] (a terminal clamps @tt{ESC[0;0H} to the top-left cell,
and the tracked cursor is normalized the same way).

@subsection{Cursor}

@defproc[(cursor-up [n exact-nonnegative-integer?]) void?]
@defproc[(cursor-down [n exact-nonnegative-integer?]) void?]
@defproc[(cursor-left [n exact-nonnegative-integer?]) void?]
@defproc[(cursor-right [n exact-nonnegative-integer?]) void?]
@defproc[(cursor-move [row exact-nonnegative-integer?] [col exact-nonnegative-integer?]) void?]
@defproc[(cursor-col [n exact-nonnegative-integer?]) void?]
@defproc[(cursor-home) void?]
@defproc[(cursor-hide) void?]
@defproc[(cursor-show) void?]
@defproc[(put-cursor-save) void?]
Saves the cursor position (DECSC).
@defproc[(put-cursor-restore) void?]
Restores the saved cursor position (DECRC).

For the relative cursor moves (@racket[cursor-up], @racket[cursor-down],
@racket[cursor-left], @racket[cursor-right]) and their @tt{format-}
counterparts, @racket[0] is treated as @racket[1], matching terminal
behaviour for @tt{CSI 0 A/B/C/D}.

@subsection{Screen and lines}

@defproc[(screen-clear) void?]
@defproc[(screen-clear-below) void?]
@defproc[(screen-clear-above) void?]
@defproc[(line-clear) void?]
@defproc[(line-clear-right) void?]
@defproc[(line-clear-left) void?]
@defproc[(line-clear-row [row exact-nonnegative-integer?]) void?]
Clears the whole given row (1-based) without moving the terminal cursor and
without changing the tracked cursor position.
@defproc[(buffer-alt-enable) void?]
@defproc[(buffer-alt-disable) void?]

@subsection{Scrolling}

These are the VT100/ECMA-48 scrolling primitives. They are baseline
capabilities of the supported terminals, so they are not gated by capability
probing. They scroll @emph{whole rows across the full terminal width};
@racket[scroll-region] only sets top/bottom margins. Arbitrary rectangular
scrolling (only some columns) is not a VT100 baseline feature. The rectangle in
@filepath{demo/scroll.rkt} is an application-level viewport using per-cell
redraw, not native rectangular scrolling. Native left/right margins would
require @tt{DECSLRM} (@tt{CSI ?69h} plus @tt{CSI Pl;Pr s}), which is not
implemented here and is less universally supported. @racket[tui-exit] (and therefore
every @racket[with-tui] form) resets the region with
@racket[scroll-region-reset] before restoring the terminal.

@defproc[(scroll-region [top exact-positive-integer?] [bottom exact-positive-integer?]) void?]
Sets the vertical scrolling region to the inclusive 1-based range
@racket[top]..@racket[bottom] (@tt{CSI top;bottom r}, DECSTBM). Like a real
terminal, this moves the cursor to @racket[(1 1)]; the tracked cursor is
updated accordingly. If @racket[top] is not less than @racket[bottom], the
full-screen region is restored instead.
@defproc[(scroll-region-reset) void?]
Restores the full-screen scrolling region and homes the cursor (@tt{CSI r}).
@defproc[(scroll-up [n exact-nonnegative-integer?]) void?]
Scrolls the current region up by @racket[n] lines (@tt{CSI n S}, SU); the
cursor does not move. @racket[0] is treated as @racket[1].
@defproc[(scroll-down [n exact-nonnegative-integer?]) void?]
Scrolls the current region down by @racket[n] lines (@tt{CSI n T}, SD).
@defproc[(line-insert [n exact-nonnegative-integer?]) void?]
Inserts @racket[n] blank lines at the cursor row inside the current region
(@tt{CSI n L}, IL). No-op when the cursor is outside the region.
@defproc[(line-delete [n exact-nonnegative-integer?]) void?]
Deletes @racket[n] lines starting at the cursor row inside the current region
(@tt{CSI n M}, DL). No-op when the cursor is outside the region.

For a scrolling viewport, pair these with @racket[put-at] or the
@racket[put-at!] family so only the changed rows need to be repainted. Mouse
wheel input is delivered as a normal mouse event with action
@racket['scroll]; see @racket[mouse-scroll?].

A complete interactive example lives in @filepath{demo/scroll.rkt}: it fills
the screen with characters, draws a draggable rectangle, scrolls the content
inside it with the arrow keys, and supports dragging with the left mouse
button.

@subsection{Flush mode}

@defproc[(set-immediate-mode!) void?]
Every @tt{put-} call flushes immediately (the default).
@defproc[(set-buffered-mode!) void?]
@tt{put-} calls only buffer output; flush manually with @racket[flush!].
@defproc[(flush!) void?]
Flushes buffered output.

@section{Colors}

Colors come in three flavors: 16-color ANSI, 256-color, and true color
(RGB). The @tt{put-} variants print content in that color and reset after.

@defproc[(put-fg [n (integer-in 0 15)] [v any/c]) void?]
@defproc[(put-bg [n (integer-in 0 15)] [v any/c]) void?]
@defproc[(put-rgb-fg [r byte?] [g byte?] [b byte?] [v any/c]) void?]
@defproc[(put-rgb-bg [r byte?] [g byte?] [b byte?] [v any/c]) void?]
@defproc[(put-rgb-fg-bg [fr byte?] [fg byte?] [fb byte?] [br byte?] [bg byte?] [bb byte?] [v any/c]) void?]
@defproc[(put-256-fg [n (integer-in 0 255)] [v any/c]) void?]
@defproc[(put-256-bg [n (integer-in 0 255)] [v any/c]) void?]
@defproc[(put-reset) void?]
Resets all styling (the @tt{put-} counterpart of @racket[format-reset]).

@subsection{Positioned colors}

The @tt{-at} variants print in color at a fixed position. Like
@racket[put-at], they use DECSC/DECRC so the tracked cursor is untouched;
the @tt{-at!} variants update the tracked cursor position instead.

@defproc[(put-fg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 15)] [v any/c]) void?]
@defproc[(put-fg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 15)] [v any/c]) void?]
@defproc[(put-bg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 15)] [v any/c]) void?]
@defproc[(put-bg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 15)] [v any/c]) void?]
@defproc[(put-rgb-fg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [r byte?] [g byte?] [b byte?] [v any/c]) void?]
@defproc[(put-rgb-fg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [r byte?] [g byte?] [b byte?] [v any/c]) void?]
@defproc[(put-rgb-bg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [r byte?] [g byte?] [b byte?] [v any/c]) void?]
@defproc[(put-rgb-bg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [r byte?] [g byte?] [b byte?] [v any/c]) void?]
@defproc[(put-rgb-fg-bg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [fr byte?] [fg byte?] [fb byte?] [br byte?] [bg byte?] [bb byte?] [v any/c]) void?]
@defproc[(put-rgb-fg-bg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [fr byte?] [fg byte?] [fb byte?] [br byte?] [bg byte?] [bb byte?] [v any/c]) void?]
@defproc[(put-256-fg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 255)] [v any/c]) void?]
@defproc[(put-256-fg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 255)] [v any/c]) void?]
@defproc[(put-256-bg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 255)] [v any/c]) void?]
@defproc[(put-256-bg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 255)] [v any/c]) void?]

@subsection{Escape-only variants}

The @tt{-base} variants emit only the escape sequence, without content or
reset; the attribute variants emit the corresponding SGR sequence:

@defproc[(put-fg-base [n (integer-in 0 15)]) void?]
@defproc[(put-bg-base [n (integer-in 0 15)]) void?]
@defproc[(put-rgb-fg-base [r byte?] [g byte?] [b byte?]) void?]
@defproc[(put-rgb-bg-base [r byte?] [g byte?] [b byte?]) void?]
@defproc[(put-rgb-fg-bg-base [fr byte?] [fg byte?] [fb byte?] [br byte?] [bg byte?] [bb byte?]) void?]
@defproc[(put-256-fg-base [n (integer-in 0 255)]) void?]
@defproc[(put-256-bg-base [n (integer-in 0 255)]) void?]
@defproc[(put-bold) void?]
@defproc[(put-dim) void?]
@defproc[(put-italic) void?]
@defproc[(put-underline) void?]
@defproc[(put-blink) void?]
@defproc[(put-reverse) void?]

@section{Styles}

Styles are named bundles of color and attribute thunks. Define them once,
then apply by name. @racket[style-define!] registers every style in both a
256-color and a 16-color registry; the active registry is selected by
@racket[current-registry] (see @racket[use-color-from-features!]).

@subsection{Usage}

@racketblock[
;; define: colors + attributes in any combination, applied in order
(style-define! 'fancy clr-yellow bclr-blue attr-bold attr-underline)

(put-styled 'fancy "Combined style")     ; styled text, auto reset
(put-styled-at  5 10 'fancy "fixed")     ; cursor untouched (DECSC/DECRC)
(put-styled-at! 5 10 'fancy "cursor")    ; updates tracked cursor

;; batching: each format-styled carries its own reset
(put-format-bytes
 (format-styled 'title "Title")
 (format-styled 'info "body text"))
]

The two registries give automatic 256/16-color fallback: plain
@racket[color-fg]/@racket[attr-bold] register the same value in both, while
@racket[color-fg*] and @racket[color-bg*] take separate values for each:

@racketblock[
(style-define! 'status (color-fg* 46 2) attr-bold)  ; 256: bright green / 16: green
]

@racket[style->bytes] returns the precomputed escape bytes for a style; it is
what @racket[format-styled] uses internally. An undefined style name is a
no-op: it produces empty bytes without raising an error.

@defproc[(style-define! [name symbol?] [spec (or/c procedure? color-thunk?)] ...) void?]
Registers @racket[name] from color/attribute thunks such as @racket[color-fg],
@racket[color-bg], @racket[attr-bold], or @racket[color-fg*].

@defproc[(style-apply! [name symbol?]) void?]
Applies the style currently registered under @racket[name] (no-op if unknown).
@defproc[(style-reset) void?]
Resets all styling.
@defproc[(style->bytes [name symbol?]) bytes?]
Returns the escape-sequence bytes for @racket[name].

@defproc[(put-styled [name symbol?] [v any/c]) void?]
Prints @racket[v] in style @racket[name], then resets.
@defproc[(put-styled-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [name symbol?] [v any/c]) void?]
@defproc[(put-styled-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [name symbol?] [v any/c]) void?]

@defproc[(put-styled-bold [v any/c]) void?]
@defproc[(put-styled-bold-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-bold-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-dim [v any/c]) void?]
@defproc[(put-styled-dim-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-dim-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-italic [v any/c]) void?]
@defproc[(put-styled-italic-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-italic-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-underline [v any/c]) void?]
@defproc[(put-styled-underline-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-underline-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-blink [v any/c]) void?]
@defproc[(put-styled-blink-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-blink-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-reverse [v any/c]) void?]
@defproc[(put-styled-reverse-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
@defproc[(put-styled-reverse-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) void?]
Attribute-styled output: bold, dim, italic, underline, blink, reverse, each with
@tt{-at} (fixed position, cursor untouched) and @tt{-at!} (updates tracked
cursor) variants. The @tt{put-} counterparts of @racket[format-styled-bold]
and friends.

@subsection{Color and attribute constructors}

@defproc[(color-fg [n (integer-in 0 15)]) procedure?]
@defproc[(color-bg [n (integer-in 0 15)]) procedure?]
@defproc[(color256-fg [n (integer-in 0 255)]) procedure?]
@defproc[(color256-bg [n (integer-in 0 255)]) procedure?]
@defproc[(color-rgb-fg [r byte?] [g byte?] [b byte?]) procedure?]
@defproc[(color-rgb-bg [r byte?] [g byte?] [b byte?]) procedure?]

@defproc[(color-fg* [c256 (integer-in 0 255)] [c16 (integer-in 0 15)]) color-thunk?]
A two-registry color: uses @racket[c256] when the 256-color registry is
active, @racket[c16] otherwise.
@defproc[(color-bg* [c256 (integer-in 0 255)] [c16 (integer-in 0 15)]) color-thunk?]

@defproc[(color-thunk? [v any/c]) boolean?]
True for the opaque two-registry value returned by @racket[color-fg*] and
@racket[color-bg*]; such a value can be passed to @racket[style-define!] but
is not itself a procedure.

@defproc[(attr-bold) void?]
@defproc[(attr-dim) void?]
@defproc[(attr-italic) void?]
@defproc[(attr-underline) void?]
@defproc[(attr-blink) void?]
@defproc[(attr-reverse) void?]

@defproc[(clr-black) void?]
@defproc[(clr-red) void?]
@defproc[(clr-green) void?]
@defproc[(clr-yellow) void?]
@defproc[(clr-blue) void?]
@defproc[(clr-magenta) void?]
@defproc[(clr-cyan) void?]
@defproc[(clr-white) void?]
@defproc[(clr-default) void?]
16-color foreground shorthands for @racket[style-define!]: @racket[clr-red]
is @racket[(color-fg 1)], @racket[clr-blue] is @racket[(color-fg 4)], and
so on; @racket[clr-default] is ANSI color 9.

@defproc[(bclr-black) void?]
@defproc[(bclr-red) void?]
@defproc[(bclr-green) void?]
@defproc[(bclr-yellow) void?]
@defproc[(bclr-blue) void?]
@defproc[(bclr-magenta) void?]
@defproc[(bclr-cyan) void?]
@defproc[(bclr-white) void?]
@defproc[(bclr-default) void?]
16-color background shorthands: @racket[bclr-blue] is @racket[(color-bg 4)],
and so on.

@subsection{Color mode}

@defparam[current-registry registry hash?]{
The active style registry. @racket[style-define!] writes into both the
256-color and 16-color registries, while @racket[style-apply!] and
@racket[style->bytes] read whichever one is current. Changed by
@racket[use-256color!], @racket[use-16color!] and
@racket[use-color-from-features!].
}

@defproc[(use-256color!) void?]
Selects the 256-color style registry.
@defproc[(use-16color!) void?]
Selects the 16-color style registry.
@defproc[(use-color-from-features! [f features?]) (or/c '16 '256 'truecolor)]{
Selects the style registry according to the terminal capabilities in
@racket[f] (a @racket[features] value). Called automatically by
@racket[tui-init] after capability probing.
}

@subsection{Built-in styles}

The following styles are pre-registered by the library:

@itemize[
  @item{Basic: @racket['red] @racket['green] @racket['blue] @racket['yellow]
        @racket['cyan] @racket['magenta] @racket['white]}
  @item{Levels: @racket['error] @racket['warning] @racket['info] @racket['success]}
  @item{Text: @racket['title] @racket['subtitle] @racket['heading] @racket['border]
        @racket['border-bold]}
  @item{Widgets: @racket['button] @racket['button-hover] @racket['button-pressed]
        @racket['button-disabled]}
  @item{Menus: @racket['menu-item] @racket['menu-selected] @racket['menu-key]
        @racket['menu-shortcut]}
  @item{Lists: @racket['list-item] @racket['list-selected] @racket['list-alternate]}
  @item{Dialogs: @racket['dialog-title] @racket['dialog-body] @racket['dialog-button]
        @racket['dialog-highlight]}
  @item{Status: @racket['status-bar] @racket['status-good] @racket['status-warning]
        @racket['status-bad]}
  @item{Input: @racket['input-normal] @racket['input-focus] @racket['input-error]}
  @item{Misc: @racket['cursor] @racket['selection] @racket['scroll-track]
        @racket['scroll-thumb]}
]

@section{Format functions}

The @tt{format-} functions return byte strings without writing anything.
They are meant to be collected and written in one batch with
@racket[put-format-bytes] or @racket[put-bytes]. Each value-taking variant
appends content and a style reset, so @racket[format-reset] is only needed
once at the end of a batch.

@defproc[(format-cursor-move [row exact-nonnegative-integer?] [col exact-nonnegative-integer?]) bytes?]
Coordinates are 1-based; @racket[0] is treated as @racket[1].
@defproc[(format-cursor-up [n exact-nonnegative-integer?]) bytes?]
@defproc[(format-cursor-down [n exact-nonnegative-integer?]) bytes?]
@defproc[(format-cursor-left [n exact-nonnegative-integer?]) bytes?]
@defproc[(format-cursor-right [n exact-nonnegative-integer?]) bytes?]
@defproc[(format-cursor-col [n exact-nonnegative-integer?]) bytes?]
@defthing[format-cursor-home bytes?]
@defthing[format-cursor-hide bytes?]
@defthing[format-cursor-show bytes?]
@defthing[format-cursor-save bytes?]
@defthing[format-cursor-restore bytes?]
@defthing[format-screen-clear bytes?]
@defthing[format-screen-clear-below bytes?]
@defthing[format-screen-clear-above bytes?]
@defthing[format-line-clear bytes?]
@defthing[format-line-clear-right bytes?]
@defthing[format-line-clear-left bytes?]
@defproc[(format-line-clear-row [row exact-nonnegative-integer?]) bytes?]
@defproc[(format-scroll-region [top exact-positive-integer?] [bottom exact-positive-integer?]) bytes?]
Returns DECSTBM bytes (@tt{CSI top;bottom r}). If @racket[top] is not less
than @racket[bottom], returns @racket[format-scroll-region-reset]. Writing
these bytes makes the terminal home its cursor; use
@racket[scroll-region] if you also want the tracked cursor updated.
@defthing[format-scroll-region-reset bytes?]
@defproc[(format-scroll-up [n exact-nonnegative-integer?]) bytes?]
@defproc[(format-scroll-down [n exact-nonnegative-integer?]) bytes?]
@defproc[(format-line-insert [n exact-nonnegative-integer?]) bytes?]
@defproc[(format-line-delete [n exact-nonnegative-integer?]) bytes?]
Return @tt{SU/SD/IL/DL} bytes. @racket[0] is treated as @racket[1].
@defthing[format-buffer-alt-enable bytes?]
@defthing[format-buffer-alt-disable bytes?]
@defthing[format-reset bytes?]
@defthing[format-bold bytes?]
@defthing[format-dim bytes?]
@defthing[format-italic bytes?]
@defthing[format-underline bytes?]
@defthing[format-blink bytes?]
@defthing[format-reverse bytes?]
The zero-argument escape sequences above are predefined @racket[bytes?]
constants (for example @racket[format-reset] is @racket[#"\e[0m"]); pass
them to @racket[put-bytes] or combine them with @racket[bytes-append].
Parameterized sequences (@racket[format-line-clear-row] and the
@racket[format-scroll-*] / @racket[format-line-insert] /
@racket[format-line-delete] procedures) return bytes when called.

@defproc[(format-content [v any/c]) bytes?]
Converts @racket[v] to a byte string (bytes pass through, strings become
UTF-8, other values use @racket[~a]).

@defproc[(format-fg [n (integer-in 0 15)] [v any/c]) bytes?]
@defproc[(format-bg [n (integer-in 0 15)] [v any/c]) bytes?]
@defproc[(format-rgb-fg [r byte?] [g byte?] [b byte?] [v any/c]) bytes?]
@defproc[(format-rgb-bg [r byte?] [g byte?] [b byte?] [v any/c]) bytes?]
@defproc[(format-rgb-fg-bg [fr byte?] [fg byte?] [fb byte?] [br byte?] [bg byte?] [bb byte?] [v any/c]) bytes?]
@defproc[(format-256-fg [n (integer-in 0 255)] [v any/c]) bytes?]
@defproc[(format-256-bg [n (integer-in 0 255)] [v any/c]) bytes?]
@defproc[(format-fg-base [n (integer-in 0 15)]) bytes?]
@defproc[(format-bg-base [n (integer-in 0 15)]) bytes?]
@defproc[(format-rgb-fg-base [r byte?] [g byte?] [b byte?]) bytes?]
@defproc[(format-rgb-bg-base [r byte?] [g byte?] [b byte?]) bytes?]
@defproc[(format-rgb-fg-bg-base [fr byte?] [fg byte?] [fb byte?] [br byte?] [bg byte?] [bb byte?]) bytes?]
@defproc[(format-256-fg-base [n (integer-in 0 255)]) bytes?]
@defproc[(format-256-bg-base [n (integer-in 0 255)]) bytes?]

@defproc[(format-styled [name symbol?] [v any/c]) bytes?]
@defproc[(format-styled* [name symbol?] [v any/c]) bytes?]
Like @racket[format-styled], but without the trailing reset.
@defproc[(format-styled-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [name symbol?] [v any/c]) bytes?]
@defproc[(format-styled-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [name symbol?] [v any/c]) bytes?]
@defproc[(format-styled-bold [v any/c]) bytes?]
@defproc[(format-styled-bold-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-bold-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-dim [v any/c]) bytes?]
@defproc[(format-styled-dim-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-dim-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-italic [v any/c]) bytes?]
@defproc[(format-styled-italic-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-italic-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-underline [v any/c]) bytes?]
@defproc[(format-styled-underline-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-underline-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-blink [v any/c]) bytes?]
@defproc[(format-styled-blink-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-blink-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-reverse [v any/c]) bytes?]
@defproc[(format-styled-reverse-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-styled-reverse-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]

@defproc[(format-content-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-content-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [v any/c]) bytes?]
@defproc[(format-fg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 15)] [v any/c]) bytes?]
@defproc[(format-fg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 15)] [v any/c]) bytes?]
@defproc[(format-bg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 15)] [v any/c]) bytes?]
@defproc[(format-bg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 15)] [v any/c]) bytes?]
@defproc[(format-rgb-fg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [r byte?] [g byte?] [b byte?] [v any/c]) bytes?]
@defproc[(format-rgb-fg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [r byte?] [g byte?] [b byte?] [v any/c]) bytes?]
@defproc[(format-rgb-bg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [r byte?] [g byte?] [b byte?] [v any/c]) bytes?]
@defproc[(format-rgb-bg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [r byte?] [g byte?] [b byte?] [v any/c]) bytes?]
@defproc[(format-256-fg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 255)] [v any/c]) bytes?]
@defproc[(format-256-fg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 255)] [v any/c]) bytes?]
@defproc[(format-256-bg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 255)] [v any/c]) bytes?]
@defproc[(format-256-bg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [n (integer-in 0 255)] [v any/c]) bytes?]
@defproc[(format-rgb-fg-bg-at [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [fr byte?] [fg byte?] [fb byte?] [br byte?] [bg byte?] [bb byte?] [v any/c]) bytes?]
@defproc[(format-rgb-fg-bg-at! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?] [fr byte?] [fg byte?] [fb byte?] [br byte?] [bg byte?] [bb byte?] [v any/c]) bytes?]

@section{Input}

@subsection{Events}

@racket[read-event] returns a single normalized event value
(@racket[event?]); the event's type is determined by its semantics, not by
its byte encoding. Every event that carries modifiers uses a @racket[mods?]
struct: there is no positional modifier list and no polymorphic @racket[data]
payload.

@defproc[(read-event) event?]{
Reads one input event from the terminal, blocking until input arrives.
Equivalent to ncurses @tt{getch()}: the wait is a zero-CPU @racket[sync] on
stdin and resize events.
}

@defproc[(read-event-noblock) event?]{
Like @racket[read-event], but returns a @racket[null-event] immediately when
no input is available.
}

@defproc[(event? [v any/c]) boolean?]
True for any of the event structs below.

@defstruct[mods ([ctrl? boolean?] [alt? boolean?] [shift? boolean?])]{
The modifier keys held during an event.}

@defproc[(no-mods? [m mods?]) boolean?]
True when no modifier is held.

@defproc[(->mods [m any/c]) mods?]
Coerces a @racket[mods?], a positional @racket[(list ctrl? alt? shift?)], or
@racket[#f] to a @racket[mods?].

@defproc[(mods->list [m mods?]) (list/c boolean? boolean? boolean?)]
Converts a @racket[mods?] to @racket[(list ctrl? alt? shift?)].

@defstruct[key-event ([key (or/c char? symbol?)] [mods mods?])]{
A key press. @racket[key] is a @racket[char?] for a character key (printable,
control, or multi-byte) or a @racket[symbol?] for a named key: @racket['up]
@racket['down] @racket['left] @racket['right] @racket['home] @racket['end]
@racket['pageup] @racket['pagedown] @racket['insert] @racket['del]
@racket['backtab] @racket['tab] @racket['enter] @racket['backspace]
@racket['escape]. Both byte @tt{0x08} (@tt{^H}) and @tt{0x7F} (@tt{DEL})
map to @racket['backspace], so @racket[#:backspace] fires for either. The
Ctrl/Alt implied by the raw @tt{ctrl}/@tt{alt} event types are folded into
@racket[mods].}

@defstruct[paste-event ([bytes bytes?] [text string?])]{
Bracketed paste. @racket[bytes] is the raw payload; @racket[text] is the
UTF-8 lossy decoding (invalid bytes become U+FFFD).}

@defstruct[mouse-event ([action symbol?] [button (or/c symbol? #f)] [x exact-nonnegative-integer?] [y exact-nonnegative-integer?] [mods mods?])]{
@racket[action] is @racket['press] @racket['release] @racket['move] or
@racket['scroll]. @racket[button] is @racket['left] @racket['middle] or
@racket['right] for press/release, @racket['up] or @racket['down] (wheel
direction) for scroll, and @racket[#f] for move. @racket[x] and @racket[y]
are 1-based coordinates.}

@defstruct[resize-event ([rows exact-positive-integer?] [cols exact-positive-integer?])]{}
@defstruct[null-event ()]{No input was available (@racket[read-event-noblock]).}
@defstruct[other-event ([type symbol?] [data any/c] [mods mods?])]{
An event that could not be normalized (for example an unrecognized escape
sequence). @racket[type] and @racket[data] are the raw low-level values.}

@defproc[(byte->key [b byte?]) (or/c char? symbol?)]
Maps a raw single byte to a key: a named symbol (@racket['tab]
@racket['enter] @racket['backspace] @racket['escape]) or a @racket[char?].

@defproc[(normalize-event [type symbol?] [data any/c] [mods (or/c #f (list/c boolean? boolean? boolean?))]) event?]
Normalizes a raw @racket[(values type data mods)] triple (as returned by
@racket[read-event/raw]) into an event value.

@subsection{High-level: build-input and event loops}

@defproc[(build-input
          [#:key on-key (or/c (-> (or/c char? symbol?) mods? any) #f) #f]
          [#:text on-text (or/c (-> string? any) #f) #f]
          [#:paste on-paste (or/c (-> bytes? any) #f) #f]
          [#:mouse on-mouse (or/c (-> symbol? (or/c symbol? #f) exact-nonnegative-integer? exact-nonnegative-integer? mods? any) #f) #f]
          [#:resize on-resize (or/c (-> exact-positive-integer? exact-positive-integer? any) #f) #f]
          [#:null on-null (or/c (-> any) #f) #f]
          [#:any on-any (or/c (-> event? any) #f) #f]
          [#:tab on-tab (or/c (-> any) #f) #f]
          [#:backtab on-backtab (or/c (-> any) #f) #f]
          [#:space on-space (or/c (-> any) #f) #f]
          [#:enter on-enter (or/c (-> any) #f) #f]
          [#:backspace on-backspace (or/c (-> any) #f) #f]
          [#:escape on-escape (or/c (-> any) #f) #f]
          [#:up on-up (or/c (-> any) #f) #f]
          [#:down on-down (or/c (-> any) #f) #f]
          [#:left on-left (or/c (-> any) #f) #f]
          [#:right on-right (or/c (-> any) #f) #f]
          [#:delete on-delete (or/c (-> any) #f) #f]
          [#:insert on-insert (or/c (-> any) #f) #f]
          [#:home on-home (or/c (-> any) #f) #f]
          [#:end on-end (or/c (-> any) #f) #f]
          [#:pageup on-pageup (or/c (-> any) #f) #f]
          [#:pagedown on-pagedown (or/c (-> any) #f) #f])
         (-> event? any)]{
Builds an event handler from callback keywords. Every keyword is optional; an
event without a matching callback falls through to @racket[#:any], or is
ignored. The returned function has type @racket[(-> event? any)] and is
passed to @racket[loop-input] or called with @racket[(read-event)].

Dispatch priority (built in): @tt{null} > @tt{resize} > @tt{paste} >
@tt{mouse} > @tt{key}. Within a @racket[key-event], an unmodified named key
first tries its shortcut callback (@racket[#:tab], @racket[#:up], ...); then
a printable character (no Ctrl/Alt) goes to @racket[#:text]; otherwise the
key goes to @racket[#:key]. A paste tries @racket[#:paste], then
@racket[#:text].

Special keys are checked @emph{before} the generic character handler: a
single-byte special key (@tt{tab}, @tt{enter}, @tt{escape}, @tt{backspace})
is never delivered to @racket[#:text] or @racket[#:key], and @racket[#\space]
is claimed by @racket[#:space] (when set) before it can reach @racket[#:text].
A modified key (for example Ctrl+Up or Ctrl+Space) never matches a shortcut
and goes to @racket[#:key] with its modifiers.

@subsubsection{Callback arguments}

All keywords are optional; an event without a matching callback falls through
to @racket[#:any], or is ignored if @racket[#:any] is absent.

@tabular[#:sep @hspace[1]
  (list (list @bold{Keyword} @bold{Callback} @bold{Argument types})
        (list @racket[#:key] @racket[(key mods)] @elem{@racket[key] --- @racket[(or/c char? symbol?)]; @racket[mods] --- @racket[mods?]. Every key not handled by a shortcut or @racket[#:text].})
        (list @racket[#:text] @racket[(str)] @elem{@racket[str] --- @racket[string?], one printable character (ASCII or UTF-8) or pasted text.})
        (list @racket[#:paste] @racket[(bytes)] @elem{@racket[bytes] --- @racket[bytes?], raw pasted content.})
        (list @racket[#:mouse] @racket[(action button x y mods)] @elem{@racket[action] --- @racket[symbol?]; @racket[button] --- @racket[(or/c symbol? #f)]; @racket[x] @racket[y] --- @racket[exact-nonnegative-integer?]; @racket[mods] --- @racket[mods?].})
        (list @racket[#:resize] @racket[(rows cols)] @elem{@racket[rows] @racket[cols] --- @racket[exact-positive-integer?].})
        (list @racket[#:null] @racket[()] "No input available (noblock loop).")
        (list @racket[#:any] @racket[(ev)] @elem{@racket[ev] --- @racket[event?], fallback for every unhandled event.})
        (list @racket[#:tab] @racket[()] "Tab, no arguments")
        (list @racket[#:backtab] @racket[()] "Shift+Tab, no arguments")
        (list @racket[#:space] @racket[()] "Space, no arguments")
        (list @racket[#:enter] @racket[()] "Enter, no arguments")
        (list @racket[#:backspace] @racket[()] "Backspace, no arguments")
        (list @racket[#:escape] @racket[()] "Escape, no arguments")
        (list @racket[#:up] @racket[()] "Arrow up, no arguments")
        (list @racket[#:down] @racket[()] "No arguments")
        (list @racket[#:left] @racket[()] "No arguments")
        (list @racket[#:right] @racket[()] "No arguments")
        (list @racket[#:delete] @racket[()] "Delete, no arguments")
        (list @racket[#:insert] @racket[()] "No arguments")
        (list @racket[#:home] @racket[()] "No arguments")
        (list @racket[#:end] @racket[()] "No arguments")
        (list @racket[#:pageup] @racket[()] "No arguments")
        (list @racket[#:pagedown] @racket[()] "No arguments"))
]

The shortcut callbacks only fire for an unmodified named key. A modified
named key (for example Ctrl+Up) always goes to @racket[#:key] with its
@racket[mods?].

@subsubsection{Example}

@racketblock[
(define handler
  (build-input
    #:text   (lambda (s)   (insert-text s))
    #:key    (lambda (key mods)
               (cond [(and (char? key) (mods-ctrl? mods))
                      (printf "Ctrl+~a\n" key)]
                     [else (printf "key ~a~a\n"
                                   (if (mods-alt? mods) "Alt+" "")
                                   key)]))
    #:up     (lambda ()    (cursor-up 1))
    #:enter  (lambda ()    (newline))
    #:mouse  (lambda (action button x y mods)
               (printf "mouse ~a ~a (~a,~a) ctrl=~a\n"
                       action button x y (mods-ctrl? mods)))
    #:resize (lambda (rows cols) (printf "~ax~a\n" rows cols))
    #:any    (lambda (ev)  (printf "unhandled: ~a\n" ev))))
]
}

@defform[(loop-input handler ...)]{
Reads events forever and calls each @racket[handler] (a @racket[(-> event? any)]
function) with the event. Macro that expands to a loop.
}

@defform[(loop-input-noblock handler ...)]{
Like @racket[loop-input], using @racket[read-event-noblock].
}

@defform[(loop-input/stop stop-expr handler ...)]{
Like @racket[loop-input], but re-evaluates @racket[stop-expr] after each
event and stops when it is true.
}

@defform[(loop-input-noblock/stop stop-expr handler ...)]{
Like @racket[loop-input/stop], using @racket[read-event-noblock].
}

@subsection{Low-level: read-event/raw}

The raw byte-level parser remains available for terminal debugging or custom
protocols. It returns a polymorphic triple; prefer @racket[read-event] in
application code.

@defproc[(read-event/raw) (values symbol? (or/c bytes? list? pair?) (or/c #f (list/c boolean? boolean? boolean?)))]{
Reads one raw event, blocking. Returns @racket[(values type data mods)]:
@racket[type] is an event-type symbol, @racket[data] is @racket[bytes?] for
keys/paste, @racket[list?] for mouse, or @racket[(cons/c ...)] for resize,
and @racket[mods] is @racket[#f] or @racket[(list ctrl? alt? shift?)].
}

@defproc[(read-event-noblock/raw) (values symbol? (or/c bytes? list? pair?) (or/c #f (list/c boolean? boolean? boolean?)))]
Like @racket[read-event/raw], but returns immediately with type
@racket['null] when no input is available.

@defproc[(classify-byte [b byte?]) (or/c 'ctrl 'escape 'utf8 'key)]
Classifies the first byte of an input sequence. The single-byte special keys
(TAB, LF, CR, ESC, Backspace) are excluded before the generic control range,
so they reach their dedicated handling instead of being treated as a
Ctrl+letter. This ordering is what makes @racket['backspace] work for both
@tt{0x08} and @tt{0x7F}.

@defproc[(event-null? [type symbol?]) boolean?]
@defproc[(event-key? [type symbol?]) boolean?]
@defproc[(event-utf8? [type symbol?]) boolean?]
@defproc[(event-seq? [type symbol?]) boolean?]
@defproc[(event-ctrl? [type symbol?]) boolean?]
@defproc[(event-alt? [type symbol?]) boolean?]
@defproc[(event-mod-seq? [type symbol?]) boolean?]
@defproc[(event-resize? [type symbol?]) boolean?]
@defproc[(event-up? [type symbol?]) boolean?]
@defproc[(event-down? [type symbol?]) boolean?]
@defproc[(event-left? [type symbol?]) boolean?]
@defproc[(event-right? [type symbol?]) boolean?]
@defproc[(event-del? [type symbol?]) boolean?]
@defproc[(event-insert? [type symbol?]) boolean?]
@defproc[(event-home? [type symbol?]) boolean?]
@defproc[(event-end? [type symbol?]) boolean?]
@defproc[(event-pageup? [type symbol?]) boolean?]
@defproc[(event-pagedown? [type symbol?]) boolean?]
@defproc[(event-backtab? [type symbol?]) boolean?]
@defproc[(event-mouse? [type symbol?]) boolean?]
@defproc[(event-paste? [type symbol?]) boolean?]
Predicates on the raw event @racket[type].

@defproc[(event-tab? [type symbol?] [data bytes?]) boolean?]
@defproc[(event-space? [type symbol?] [data bytes?]) boolean?]
@defproc[(event-backspace? [type symbol?] [data bytes?]) boolean?]
@defproc[(event-enter? [type symbol?] [data bytes?]) boolean?]
@defproc[(event-escape? [type symbol?] [data bytes?]) boolean?]
Predicates that also check the key byte in @racket[data].

@defproc[(ctrl->char [data bytes?]) (or/c char? #f)]
Returns the letter of a Ctrl+letter raw event.
@defproc[(alt->char [data bytes?]) (or/c char? #f)]
Returns the character of an Alt+character raw event.
@defproc[(mod-seq->char [data bytes?]) (or/c char? #f)]
Returns the character of a @tt{modifyOtherKeys} raw event, or @racket[#f].
@defproc[(mod-seq->key [data bytes?]) (or/c symbol? #f)]
Returns the navigation-key symbol of a modified key raw event, or @racket[#f].

@defproc[(event->string [data bytes?]) string?]
Decodes UTF-8 raw event data to a string.
@defproc[(event->byte [data bytes?]) (or/c byte? #f)]
Extracts a single byte from raw event data.

@defproc[(mouse-press? [detail list?]) boolean?]
@defproc[(mouse-release? [detail list?]) boolean?]
@defproc[(mouse-move? [detail list?]) boolean?]
@defproc[(mouse-scroll? [detail list?]) boolean?]
@defproc[(mouse-left? [detail list?]) boolean?]
@defproc[(mouse-middle? [detail list?]) boolean?]
@defproc[(mouse-right? [detail list?]) boolean?]
@defproc[(scroll-up? [detail list?]) boolean?]
@defproc[(scroll-down? [detail list?]) boolean?]
Predicates on the raw mouse @racket[detail] list.

@defproc[(mouse-x [detail list?]) exact-nonnegative-integer?]
@defproc[(mouse-y [detail list?]) exact-nonnegative-integer?]
@defproc[(get-mouse-pos [detail list?]) (values exact-nonnegative-integer? exact-nonnegative-integer?)]
@defproc[(mouse-modifiers [detail list?]) (list/c boolean? boolean? boolean?)]

@defproc[(get-resize-rows [data (cons/c exact-positive-integer? exact-positive-integer?)]) exact-positive-integer?]
@defproc[(get-resize-cols [data (cons/c exact-positive-integer? exact-positive-integer?)]) exact-positive-integer?]
@defproc[(get-resize-size [data (cons/c exact-positive-integer? exact-positive-integer?)]) (values exact-positive-integer? exact-positive-integer?)]

@subsection{CSI extension hook}

@defparam[current-csi-event-parser parser (or/c #f (-> bytes? (or/c event? #f)))]{
A parameter holding either @racket[#f] (the default) or a procedure that
receives an already-framed CSI byte string, after paste/mouse handling and
before the legacy ANSI parser. Returning an event claims the sequence;
returning @racket[#f] falls back to the normal parser.
}

@defparam[current-key-protocol protocol (or/c 'ansi 'kitty)]{
The key protocol of the active session: @racket['ansi] (the default) or
@racket['kitty]. It only records which protocol is enabled;
@racket[current-csi-event-parser] is the actual extension point.
}

@defthing[EVENT-READY symbol?]{
The raw event-type symbol (@racket['ready]) that @racket[read-event/raw] uses to
report a claimed sequence as @racket[(values EVENT-READY event #f)].
@racket[normalize-event] passes such an event through unchanged. The
@tt{tui/kitty} keyboard protocol is implemented with this hook.
}

@section{Terminal}

@defproc[(terminal?) boolean?]
True when the current input port is a terminal (@tt{isatty}).

@defproc[(enter-raw-mode!) void?]
Turns off canonical mode and echo, disables signal generation, and enables
extended input processing. Used internally by @racket[tui-init].
@defproc[(exit-raw-mode!) void?]
Restores the saved terminal state.
@defproc[(enter-raw-mode-keep-echo!) void?]
Raw mode but keeps echo on. Used internally by
@racket[tui-init-no-buffer-echo].

@defproc[(call-with-terminal-reply [thunk (-> any)] [#:vtime vtime real? 1]) any]
Runs @racket[thunk] with the terminal in a blocking one-byte mode, so a
terminal reply (for example from a DSR query) can be read without hanging.
The optional @racket[vtime] (tenths of a second, default @racket[1]) bounds
the wait between bytes.

@defproc[(make-stdin-evt) evt?]
A synchronizable event that is ready when stdin has input.

@defproc[(get-window-size [fd exact-integer? 0]) (values (or/c exact-positive-integer? #f) (or/c exact-positive-integer? #f))]
Returns the terminal size as @racket[(values rows cols)], or
@racket[(values #f #f)] if the ioctl fails. @racket[fd] defaults to stdin,
matching the fd used for raw mode and input, so it keeps working when stdout
is redirected. (The char backend ignores @racket[fd] and reports the scripted
screen size instead.)

@defproc[(resize-monitor-start) void?]
Starts a background thread watching for SIGWINCH; resizes are reported as
@racket['resize] events by @racket[read-event].

On Linux the monitor verifies (via @tt{/proc/self/task/*/status}) that SIGWINCH
is blocked in every OS thread before starting. Android/Termux SELinux denies
app domains @tt{proc:file} reads, so that verification is skipped there (or
when @envvar{TUI_RESIZE_PROC_CHECK} is @racket["0"]); set it to @racket["1"] to
force the check.
@defproc[(resize-monitor-stop) void?]
Stops the resize monitor.
@defproc[(make-resize-evt) evt?]
A synchronizable event that is ready when the terminal has been resized.

@subsection{Platform detection}

@defproc[(android?) boolean?]
True when running on Android. Racket BC reports @racket['android] for
@racket[(system-type 'os*)] under @tt{__ANDROID__} (Racket CS reports
@racket['linux]).

@defproc[(termux?) boolean?]
True inside Termux. Detected from @envvar{TERMUX_VERSION} /
@envvar{TERMUX_APP__PACKAGE_NAME}, falling back to a @tt{com.termux} path in
@envvar{PREFIX} or @envvar{HOME}.

@defproc[(termux-home) (or/c string? #f)]
The Termux home directory (@envvar{HOME}), or @racket[#f] when not in Termux.
Useful for config/temp files; it cannot replace @tt{/proc}.

@defproc[(termux-prefix) (or/c string? #f)]
The Termux prefix (@envvar{PREFIX}), or @racket[#f] when not in Termux.

@section{Cursor state}

The library tracks the cursor position in two parameters; @tt{-at} functions
update it.

@defthing[current-cursor-row exact-nonnegative-integer?]{
The tracked cursor row (1-based).}
@defthing[current-cursor-col exact-nonnegative-integer?]{
The tracked cursor column (1-based).}

@defproc[(set-cursor! [row exact-nonnegative-integer?] [col exact-nonnegative-integer?]) void?]
@defproc[(get-cursor) (values exact-nonnegative-integer? exact-nonnegative-integer?)]
@defproc[(update-cursor!) (values exact-nonnegative-integer? exact-nonnegative-integer?)]
Sends a DSR query (@tt{ESC[6n}) and parses the terminal's reply to refresh
the tracked cursor position.

@section{Configuration constants}

@defthing[ESCDELAY real?]{
Timeout between bytes of an escape sequence (seconds), used to distinguish a
lone @tt{ESC} key press from a control sequence. Default @racket[0.05].}

@defthing[CSI-MAX-BYTES exact-positive-integer?]{
Maximum CSI sequence length before truncation. Default @racket[32].}

@defthing[PASTE-MAX-BYTES exact-positive-integer?]{
Maximum bracketed-paste length. Default @racket[1048576] (1 MiB).}

@defthing[UTF8-READ-TIMEOUT real?]{
Timeout for reading UTF-8 continuation bytes. Default @racket[0.5].}

@defthing[PASTE-READ-TIMEOUT real?]{
Timeout between bytes while reading a paste. Default @racket[1.0].}

@section{Complete example}

@racketblock[
(require tui)

(define (draw-ui)
  (define buffer
    (bytes-append
     format-screen-clear
     (format-cursor-move 0 0)
     (format-rgb-fg 255 255 0) #"=== TUI Demo ===" format-reset
     (format-cursor-move 2 0)
     (format-rgb-fg 0 255 0) #"Press 'q' to quit" format-reset
     (format-cursor-move 4 0)
     (format-rgb-fg 255 0 0) #"Hello, TUI!" format-reset
     (format-cursor-move 6 0)
     (format-256-fg 46 "UTF-8 support: 你好世界") format-reset))
  (put-bytes buffer))

(with-tui
 (λ ()
   (cursor-hide)
   (define running? #t)
   (define handler
     (build-input
      #:key (lambda (key mods)
               (when (eqv? key #\q)
                 (set! running? #f)))))
   (define (render-and-handle ev)
     (handler ev)
     (draw-ui))
   (loop-input/stop (not running?) render-and-handle)))
]

@section{Character backend (@tt{tui/char})}

@tt{tui/char} is a drop-in mirror of the whole API whose output goes to an
in-memory @deftech{character grid} instead of the terminal. It renders each
frame as plain text (no escape codes), which makes it practical for AI agents,
tests and CI to inspect UI state without a TTY. Unlike @tt{tui}, @tt{tui/char}
does not load termios or FFI, so it runs on any platform or sandbox.

@tt{tui/char} is an @bold{independent test sandbox}: it implements the
output / input / style / event concepts itself and reuses the same names for
convenience, but it does @bold{not} promise drop-in @racket[require]
compatibility with @tt{tui} (and @tt{tui} carries no char-specific code). The
usual flow is to get an app working against @tt{tui/char} and then port it to
@tt{tui} by hand. Capability probing (@racket[probe-caps], @racket[features],
@racket[current-features], @racket[default-features],
@racket[use-color-from-features!], @racket[current-key-protocol]) is
@tt{tui}-only; @tt{tui/char} has no terminal to probe and infers its color tier
from @racket[$TERM]. It additionally offers a debug-only layer that @tt{tui}
does not have (@racket[current-screen-size], frame history, diffs, the
scripted-input DSL).

@racketblock[
(require tui)        ; real terminal
(require tui/char)   ; character grid
]

@racketblock[
(require tui/char)

(parameterize ([current-screen-size (cons 6 30)])   ; char fixes the debug grid size
 (with-tui
  (lambda ()
    (put-bytes
     (bytes-append
      format-screen-clear
      (format-cursor-move 1 1)
      (format-rgb-fg 255 255 0 "=== TUI Demo ===")
      (format-cursor-move 3 1)
      (format-256-fg 46 "count = 42")))
    (displayln (char-frame)))))
]

prints a plain-text layout:

@verbatim|{
=== TUI Demo ===

count = 42
}|

@subsection{How it works}

Every output path in @tt{base} funnels through @racket[format-*] (which produces
ANSI bytes) and @racket[put-*] (which writes them). The character backend keeps
the same API but substitutes two leaves:

@itemlist[
  @item{@racket[format-*] returns an @deftech{op} (or op sequence) instead of
        ANSI bytes, and}
  @item{@racket[put-*] applies those ops to the character grid.}
]

Because the semantic information is available at the formatter, there is
@bold{no ANSI parsing} on the main path. @racket[bytes-append] is shadowed
(module-locally) by an op concatenator so the documented batch idiom keeps
working verbatim:

@racketblock[
(bytes-append format-screen-clear (format-cursor-move 1 1) "hi")  ; -> op sequence
]

An ANSI parser (@racket[make-ansi-parser]) is retained only as a test oracle:
the same UI rendered through ops and through ANSI bytes must agree.

@subsection{Grid output, cursor and attributes}

@itemlist[
  @item{@racket[(char-frame)] returns the current screen as plain text.}
  @item{@racket[(screen->text g)] / @racket[(screen->lines g)] render a given
        grid; @racket[#:trim-right?] defaults to @racket[#t].}
  @item{@racket[(screen-ref g row col)] returns a cell;
        @racket[cell-text], @racket[cell-fg], @racket[cell-bg] and
        @racket[cell-attrs] read it. @racket[(style->string c)] renders a
        readable style such as @racket["fg#1 bold"].}
  @item{@racket[(screen-current-style g)] reports the SGR state that the next
        character would carry.}
  @item{@racket[(screen-styled-cells g)] lists all non-default cells;
        @racket[(screen-attr-ranges g)] compresses attributes into per-row
        ranges.}
  @item{@racket[(get-cursor)] returns @math{(row, col)} 1-based (as in
        @tt{base}); @racket[(screen-cursor g)] returns 0-based.}
]

@subsection{Scripted input and event loops}

Input comes from a script queue rather than the terminal.
@racket[(char-input-push! spec ...)] takes a deliberately ergonomic spec DSL,
where modifiers are sticky and apply to the next key token:

@itemlist[
  @item{@racket["hello"] --- type each character (UTF-8 ok);}
  @item{@racket[#\a] / @racket['enter] --- a character or named key;}
  @item{@racket['ctrl #\c], @racket['alt #\x], @racket['shift 'up],
        @racket['ctrl 'alt #\x] --- modifier(s) + key;
        @racket['shift "abc"] applies to a whole string;}
  @item{@racket['key key [mods]] --- explicit key (mods merged with any sticky ones);}
  @item{@racket['paste "a\nb"], @racket['resize 40 120],
        @racket['mouse 'press 'left 3 4], @racket['utf8 "你"] ---
        paste / resize / mouse / utf8 events;}
  @item{an @racket[event?] struct is queued as-is; the legacy
        @racket[(key mods)] and @racket[(type data mods)] forms still work.}
]
A dangling modifier (e.g. @racket['ctrl] with no following key) raises an
error. Note that char injects normalized events, not raw bytes: byte-level
decoding (@racket[current-key-protocol], ESC sequences, kitty keys) is
simulated only as far as @racket[normalize-event] goes and is otherwise a
@tt{base}-only concern.

@racket[(read-event)] @bold{blocks} by default (like the real terminal), so a
loop does not spin when there is no input; @racket[(read-event-noblock)] is the
non-blocking variant. Call @racket[(char-input-close!)] when the script ends;
@racket[(read-event)] then returns a @racket[null-event] and
@racket[(char-input-exhausted?)] can be used as the stop condition. Both
@racket[build-input] and the @racket[loop-input*] macros are provided with the
same signatures as @tt{tui}.

@subsection{Frames and bounded runs}

@racket[flush!] triggers @racket[current-frame-hook] with the current grid, but
only when the rendered character grid actually changed -- the check covers text
@italic{and} colors/attributes (@racket[current-frame-dedup?], on by default),
so a color-only change is not mistaken for an idle frame. An idle loop therefore
does not keep emitting frames. @racket[(screen-frame-log-enable! path)] appends
every frame as plain text to a file (@racket[#:diff? #t] writes only the
differences); @racket[(screen-frame-count)] and
@racket[(screen-frame-log-disable!)] complete the API.

Deduped frames are also snapshotted into a bounded in-memory history
(@racket[current-frame-history-size], 32 by default, 0 disables), so nothing is
lost even though you only print changes:

@itemlist[
  @item{@racket[(char-history)] / @racket[(char-frame-at i)] --- frame text,
        oldest to newest;}
  @item{@racket[(char-history-ref i)] --- the whole grid snapshot of frame
        @racket[i], so colors/attributes/cursor remain queryable after the
        fact;}
  @item{@racket[(char-diff)] / @racket[(frame-diff a b)] --- unified-diff text
        listing only changed rows (consecutive rows merged into one hunk);
        @racket[(char-diff #:styles? #t)] also reports style changes;}
  @item{@racket[(char-style-diff)] / @racket[(style-diff ga gb)] --- only the
        color/attribute changes, as column ranges with old @racket[->] new
        (e.g. @tt{cols 0..3 fg(255,0,0) -> fg(0,0,0)}); @racket[(grid-diff ga gb)]
        combines both;}
  @item{@racket[(char-log-enable! #:to port #:diff? #t)] --- print only the
        text+style diff of each changed frame; @racket[(char-log-disable!)]
        stops it.}
]

For deterministic debugging, @racket[char-run] processes a finite list of
events, rendering once per event and returning the sequence of frame strings
(at most one frame per event plus the initial frame), so headless runs never
flood output; with @racket[#:diff? #t] it returns the first frame followed by
one diff per change:

@racketblock[
(char-run (list #\+ #\+ #\-)
          #:handle (lambda (ev) ...)
          #:render (lambda () ...)
          #:diff? #t
          #:rows 24 #:cols 80)
]

@subsection{Related entry points}

@itemlist[
  @item{@racket[(with-tui thunk)] plus
        @racket[(parameterize ([current-screen-size (cons 24 80)]) ...)] — sized session.}
  @item{@racket[current-screen], @racket[(the-screen)],
        @racket[(current-screen-size)] — grid session state.}
  @item{@racket[(screen-size g)], @racket[(screen-cursor-cell g)],
        @racket[(screen-style-at g row col)] — queries.}
  @item{@racket[(char-history)] / @racket[(char-frame-at i)] /
        @racket[(char-diff)] — frame history and diffs.}
]

The full reference lives in @tt{base-char/README.md} in the source repository.

@section{Kitty backend (@tt{tui/kitty})}

@defmodule[tui/kitty #:use-sources ("base-kitty/event.rkt"
                                    "base-kitty/key-parse.rkt"
                                    "base-kitty/tui.rkt"
                                    "base-kitty/graphics.rkt"
                                    "base-kitty/output.rkt"
                                    "base-kitty/keys.rkt")]

@tt{tui/kitty} is an explicit startup path for terminals that support the kitty
keyboard protocol. It reuses the whole @tt{base} terminal/output stack; it is
not a fork. After changing @racket[(require tui)] to
@racket[(require tui/kitty)], the existing output, style and input APIs remain
available. Its @racket[build-input] is a superset of the base one.

@subsection{Entry and lifecycle}

@racketblock[
(require tui/kitty)

(with-kitty
 (lambda ()
   (screen-clear)
   (define ev (read-event))
   ...))
]

@defproc[(with-kitty [thunk (-> any)]
                     [#:flags flags exact-nonnegative-integer? 1]
                     [#:strict? strict? boolean? #f]
                     [#:probe-graphics? probe-graphics? boolean? #f])
         any]{
Starts a kitty session, runs @racket[thunk], and tears the session down
afterwards. Exceptions and multiple values behave exactly as in
@racket[with-tui]: cleanup runs through @racket[dynamic-wind], and an exception
from @racket[thunk] is re-raised after cleanup.
}

@defproc[(with-kitty-nobuffer [thunk (-> any)]
                              [#:flags flags exact-nonnegative-integer? 1]
                              [#:strict? strict? boolean? #f]
                              [#:probe-graphics? probe-graphics? boolean? #f])
         any]{
Like @racket[with-kitty], but stays on the main screen buffer (as
@racket[tui-init-no-buffer]).
}

@defproc[(with-kitty-nobuffer-echo [thunk (-> any)]
                                   [#:flags flags exact-nonnegative-integer? 1]
                                   [#:strict? strict? boolean? #f]
                                   [#:probe-graphics? probe-graphics? boolean? #f])
         any]{
Like @racket[with-kitty-nobuffer], but keeps terminal echo enabled.
}

@defproc[(tui-init-kitty [#:flags flags exact-nonnegative-integer? 1]
                         [#:strict? strict? boolean? #f]
                         [#:probe-graphics? probe-graphics? boolean? #f])
         void?]{
Manual entry point, symmetric with @racket[tui-init]: probes the terminal,
enters the base session, pushes the kitty keyboard flags with
@tt{CSI > flags u}, installs the kitty CSI parser, optionally probes kitty
graphics, and records the state needed by @racket[tui-exit-kitty]. Raises if a
kitty session is already active. If initialization fails partway, the
already-changed state is rolled back before the error is re-raised.
}

@defproc[(tui-init-kitty-no-buffer [#:flags flags exact-nonnegative-integer? 1]
                                   [#:strict? strict? boolean? #f]
                                   [#:probe-graphics? probe-graphics? boolean? #f])
         void?]
@defproc[(tui-init-kitty-no-buffer-echo [#:flags flags exact-nonnegative-integer? 1]
                                        [#:strict? strict? boolean? #f]
                                        [#:probe-graphics? probe-graphics? boolean? #f])
         void?]
Like @racket[tui-init-kitty], but without the alternate screen buffer
(@racket[tui-init-no-buffer]) or with echo enabled
(@racket[tui-init-no-buffer-echo]).

@defproc[(tui-exit-kitty) void?]{
Deletes the images created in the session (when the image cache is non-empty),
pops the keyboard flags with @tt{CSI < u} @emph{before} the alternate screen is
closed, then calls @racket[tui-exit]. Finally it restores the previous CSI
parser, key protocol, graphics parameters and image cache. Does nothing when no
kitty session is active.
}

@itemlist[
  @item{@racket[#:flags] defaults to @racket[1] (disambiguate) and must be in
        @racket[0] to @racket[kitty-keyboard-flags-max]; use @racket[3] for
        press/repeat/release.}
  @item{@racket[#:strict?] defaults to @racket[#f]: if the terminal does not
        answer the kitty keyboard probe, print a warning and fall back to ANSI.
        With @racket[#t], raise an error instead.}
  @item{@racket[#:probe-graphics?] defaults to @racket[#f]. Enabling it sends
        the graphics and Unicode-placeholder APC queries.}
]

@defproc[(enable-kitty-keyboard! [#:flags flags exact-nonnegative-integer? 1]) void?]{
Pushes the given flag set with @tt{CSI > flags u} and flushes. The flags are
stacked, so the matching @racket[disable-kitty-keyboard!] pops one level.
}

@defproc[(disable-kitty-keyboard!) void?]{
Pops the keyboard flags pushed by @racket[enable-kitty-keyboard!] with
@tt{CSI < u} and flushes.
}

@defproc[(with-synchronized-output [thunk (-> any)]) any]{
Runs @racket[thunk] between @tt{DECSET 2026} / @tt{DECRST 2026} (synchronized
updates) when @racket[features-sync?] reports support; otherwise calls
@racket[thunk] directly.
}

@defproc[(format-kitty-keyboard-enable [flags exact-nonnegative-integer?]) bytes?]{
Returns the push sequence @tt{CSI > flags u} as bytes without writing them.
Raises if @racket[flags] is outside @racket[0] to
@racket[kitty-keyboard-flags-max].
}

@defthing[format-kitty-keyboard-disable bytes?]{
The pop sequence @tt{CSI < u}.
}

@defthing[format-kitty-keyboard-query bytes?]{
The flags query @tt{CSI ? u}; the terminal replies with @tt{CSI ? flags u}.
}

@defthing[kitty-keyboard-flags-max exact-positive-integer?]{
The largest accepted keyboard flag value (@racket[31]). Bit 1 disambiguates
escape codes, 2 reports event types, 4 reports alternate keys, 8 reports all
keys as escape codes, and 16 reports associated text.
}

@subsection{Unified events}

User code only needs to handle @racket[key-event]. A
@racket[kitty-key-event] is a subtype, but a separate branch is not required.

@defstruct*[(kitty-mods mods) ([super? boolean?]
                               [hyper? boolean?]
                               [meta? boolean?]
                               [caps-lock? boolean?]
                               [num-lock? boolean?])]{
Extra modifier state reported by the kitty protocol. It is a subtype of
@racket[mods], so @racket[mods?], @racket[mods-ctrl?], @racket[mods-alt?] and
@racket[mods-shift?] keep working. The additional accessors are
@racket[kitty-mods-super?], @racket[kitty-mods-hyper?],
@racket[kitty-mods-meta?], @racket[kitty-mods-caps-lock?] and
@racket[kitty-mods-num-lock?]; the generic predicates below are usually more
convenient.
}

@defstruct*[(kitty-key-event key-event) ([event-type (or/c 'press 'repeat 'release)]
                                         [text (or/c string? #f)]
                                         [shifted-key (or/c char? #f)]
                                         [base-key (or/c char? #f)])]{
A key event produced by the kitty parser. The @racket[key] and @racket[mods]
fields are inherited from @racket[key-event], so @racket[key-event?],
@racket[key-event-key], @racket[key-event-mods] and
@racket[(match ev [(key-event k m) ...])] keep working.
@racket[kitty-key-event-key-event] returns the same value viewed as a plain
@racket[key-event]. @racket[text] is the associated text reported with flag 16;
@racket[shifted-key] and @racket[base-key] are the alternate keys reported with
flag 4.
}

@defproc[(kitty-key->event [k kitty-key?]) event?]{
Converts a parsed @racket[kitty-key] into a @racket[kitty-key-event]. A pure
text event (key code @racket[0]) takes its key from the first character of the
text; an event with neither a key nor text becomes an @racket[other-event].
}

@defproc[(key-event-type [ev key-event?]) (or/c 'press 'repeat 'release)]
@defproc[(key-event-text [ev key-event?]) (or/c string? #f)]
@defproc[(key-event-shifted-key [ev key-event?]) (or/c char? #f)]
@defproc[(key-event-base-key [ev key-event?]) (or/c char? #f)]
@defproc[(key-event-press? [ev key-event?]) boolean?]
@defproc[(key-event-repeat? [ev key-event?]) boolean?]
@defproc[(key-event-release? [ev key-event?]) boolean?]
Generic accessors that work for both ANSI and kitty key events. Plain ANSI
events report @racket['press] and @racket[#f] for the kitty-specific fields.

@defproc[(mods-super? [m any/c]) boolean?]
@defproc[(mods-hyper? [m any/c]) boolean?]
@defproc[(mods-meta? [m any/c]) boolean?]
@defproc[(mods-caps-lock? [m any/c]) boolean?]
@defproc[(mods-num-lock? [m any/c]) boolean?]
Additional modifier predicates. They return @racket[#f] for a plain ANSI
@racket[mods], so they are safe to call on any event's modifiers.

@racketblock[
(define ev (read-event))
(match ev
  [(key-event key mods)
   (list key
         mods
         (key-event-type ev)     ; 'press | 'repeat | 'release
         (key-event-text ev)     ; string | #f
         (key-event-shifted-key ev)
         (key-event-base-key ev))])
]

The low-level @racket[read-event/raw] interface may return
@racket[EVENT-READY] for kitty keys; application logic should use
@racket[read-event] or @racket[build-input].

@subsection{build-input}

@defproc[#:link-target? #f (build-input
          [#:key on-key (or/c (-> (or/c char? symbol?) mods? any) #f) #f]
          [#:text on-text (or/c (-> string? any) #f) #f]
          [#:paste on-paste (or/c (-> bytes? any) #f) #f]
          [#:mouse on-mouse (or/c (-> symbol? (or/c symbol? #f) exact-nonnegative-integer? exact-nonnegative-integer? mods? any) #f) #f]
          [#:resize on-resize (or/c (-> exact-positive-integer? exact-positive-integer? any) #f) #f]
          [#:null on-null (or/c (-> any) #f) #f]
          [#:any on-any (or/c (-> event? any) #f) #f]
          [#:tab on-tab (or/c (-> any) #f) #f]
          [#:backtab on-backtab (or/c (-> any) #f) #f]
          [#:space on-space (or/c (-> any) #f) #f]
          [#:enter on-enter (or/c (-> any) #f) #f]
          [#:backspace on-backspace (or/c (-> any) #f) #f]
          [#:escape on-escape (or/c (-> any) #f) #f]
          [#:up on-up (or/c (-> any) #f) #f]
          [#:down on-down (or/c (-> any) #f) #f]
          [#:left on-left (or/c (-> any) #f) #f]
          [#:right on-right (or/c (-> any) #f) #f]
          [#:delete on-delete (or/c (-> any) #f) #f]
          [#:insert on-insert (or/c (-> any) #f) #f]
          [#:home on-home (or/c (-> any) #f) #f]
          [#:end on-end (or/c (-> any) #f) #f]
          [#:pageup on-pageup (or/c (-> any) #f) #f]
          [#:pagedown on-pagedown (or/c (-> any) #f) #f]
          [#:key-release on-key-release (or/c (-> (or/c char? symbol?) mods? any) #f) #f]
          [#:key-repeat on-key-repeat (or/c (-> (or/c char? symbol?) mods? any) #f) #f])
         (-> event? any)]{
The @tt{tui/kitty} event handler builder. It accepts every keyword of the base
@racket[build-input] plus @racket[#:key-release] and @racket[#:key-repeat], and
dispatches events the same way otherwise.

Release events are not delivered to @racket[#:key] by default (they go to
@racket[#:key-release] when provided, otherwise to @racket[#:any]). Repeat
events go to @racket[#:key-repeat] when provided, otherwise they are treated as
presses. Super/Hyper/Meta are routed to @racket[#:key] instead of being treated
as text, while CapsLock/NumLock do not block text input. Multi-codepoint
associated text (flag 16) is delivered to @racket[#:text].
}

@subsection{Keyboard parser coverage}

The parser is a pure function over one already-framed CSI sequence; it never
reads a port and never changes a parameter.

@defstruct*[kitty-key ([key (or/c char? symbol? #f)]
                       [mods (list/c boolean? boolean? boolean? boolean? boolean? boolean? boolean? boolean?)]
                       [event-type (or/c 'press 'repeat 'release)]
                       [text (or/c string? #f)]
                       [shifted (or/c char? #f)]
                       [base (or/c char? #f)]
                       [raw bytes?])]{
The intermediate representation produced by @racket[parse-kitty-csi].
@racket[mods] is @racket[(list ctrl? alt? shift? super? hyper? meta?
caps-lock? num-lock?)], and @racket[key] is @racket[#f] for a pure text event.
Note that @racket[kitty-key-event-type] is the @racket[event-type] accessor of
this struct (the name is generated from the field name), while
@racket[kitty-key-event-event-type] is the accessor of
@racket[kitty-key-event]; for events prefer the generic
@racket[key-event-type].
}

@defproc[(parse-kitty-csi [seq bytes?]) (or/c kitty-key? #f)]{
Parses a complete @tt{CSI} sequence. Returns @racket[#f] when @racket[seq] is
not a kitty keyboard event, so the caller can fall back to the legacy ANSI
parser.
}

@defproc[(kitty-key-code->key [code exact-nonnegative-integer?]) (or/c char? symbol? #f)]{
Maps a kitty key code to a @racket[key-event] key: @racket['escape], @racket['enter],
@racket['tab], @racket['backspace], @racket[#\space], a @racket[char?], a named
symbol for the Private Use Area functional keys (@racket['f13]--@racket['f24],
@racket['kp-*], @racket['caps-lock], ...), or an unlisted @racket['kitty-N]
symbol. Code @racket[0] (pure text) yields @racket[#f].
}

@defproc[(kitty-modifier-mask [encoded (or/c exact-nonnegative-integer? #f)])
         (list/c boolean? boolean? boolean? boolean? boolean? boolean? boolean? boolean?)]{
Decodes kitty's encoded modifier value (@racket[1] plus a bitmask) into
@racket[(list ctrl? alt? shift? super? hyper? meta? caps-lock? num-lock?)].
}

@defproc[(kitty-event-type [n (or/c exact-nonnegative-integer? #f)]) (or/c 'press 'repeat 'release)]{
Maps the encoded event type to @racket['press] (@racket[1]), @racket['repeat]
(@racket[2]) or @racket['release] (@racket[3]); other values are treated as
@racket['press].
}

@defproc[(kitty-csi-final? [b byte?]) boolean?]{
True when the byte @racket[b] is a final byte this parser handles: @tt{u},
@tt{~}, @tt{A}--@tt{F}, @tt{H}, @tt{P}, @tt{Q}, @tt{S} or @tt{Z}.
}

The parser handles:

@itemlist[
  @item{@tt{CSI unicode-key-code:alternate-key-codes ; modifiers:event-type ; text u}}
  @item{@tt{CSI number ; modifiers:event-type ~}}
  @item{@tt{CSI 1 ; modifiers:event-type [ABCDEFHPQS]}}
  @item{press / repeat / release and all kitty modifiers}
  @item{alternate shifted key, base layout key and associated text}
  @item{F1--F24, KP keys, CapsLock/ScrollLock/NumLock/Menu/PrintScreen/Pause}
  @item{@tt{CSI ? flags u} query replies are ignored}
  @item{@tt{CSI 1;5R} is left to the Cursor Position Report, not treated as F3}
]

Unrecognized sequences fall back to the base ANSI parser, including
@tt{modifyOtherKeys}.

@subsection{Graphics cache and placements}

Graphics output is opt-in and gated on a successful probe:

@racketblock[
(with-kitty #:probe-graphics? #t
 (lambda ()
   (define img (kitty-image 1 2 1 'rgb #"\0\0\0\0\0\0"))
   (put-kitty-image img)))
]

@defstruct*[kitty-image ([id exact-positive-integer?]
                         [width (or/c exact-positive-integer? #f)]
                         [height (or/c exact-positive-integer? #f)]
                         [format (or/c 'rgb 'rgba 'png 'indexed 'indexed-alpha)]
                         [data (or/c bytes? kitty-payload?)])]{
An image to transmit, described exactly as kitty's @tt{f}, @tt{s}, @tt{v} and
payload are. @racket[id] is in @racket[1] to @racket[4294967295].

@racket[format] selects the pixel format: @racket['rgb] (@tt{f=24}, 3 bytes
per pixel), @racket['rgba] (@tt{f=32}, 4 bytes per pixel), @racket['png]
(@tt{f=100}, the terminal reads the dimensions from the PNG), @racket['indexed]
(@tt{f=8}, 1 byte palette index per pixel) or @racket['indexed-alpha]
(@tt{f=16}, palette index plus alpha). For every format except @racket['png]
@racket[width] and @racket[height] are required; for direct transmission the
payload length is checked against @math{width x height x} bytes per pixel.

@racket[data] is either the payload bytes (direct transmission, @tt{t=d},
uncompressed) or a @racket[kitty-payload] that selects the medium and the
optional compression / size / offset. This library never decodes, resamples,
color-converts or re-encodes image data: the payload is forwarded verbatim
(after the base64 encoding and 4096-byte chunking that the protocol itself
requires).
}

@defstruct*[kitty-payload ([data (or/c bytes? path-string?)]
                           [medium (or/c 'direct 'file 'temp-file 'shm)]
                           [compression (or/c #f 'zlib)]
                           [offset (or/c #f exact-nonnegative-integer?)]
                           [size (or/c #f exact-positive-integer?)])]{
The @tt{t}, @tt{o}, @tt{S} and @tt{O} control keys of one image payload.
@racket[medium] says where the terminal gets the data:

@itemlist[
  @item{@racket['direct] (@tt{t=d}): @racket[data] is the payload as
        @racket[bytes?]; this library base64-encodes and chunks it.}
  @item{@racket['file] (@tt{t=f}) / @racket['temp-file] (@tt{t=t}):
        @racket[data] is a path; the terminal reads the file and this library
        never opens it. For @racket['temp-file] the path should contain
        @filepath{tty-graphics-protocol} so that kitty deletes it after
        reading.}
  @item{@racket['shm] (@tt{t=s}): @racket[data] is a POSIX shared-memory
        object name.}
]

@racket[compression] adds @tt{o=z} when @racket['zlib]; the data must already be
zlib-compressed by the caller. @racket[offset] (@tt{O}) and @racket[size]
(@tt{S}) select a slice of a file or shared-memory object. @racket[offset] is
not allowed with @racket['direct], and compressed PNG data sent directly
requires @racket[size].
}

@defproc[(make-kitty-payload [data (or/c bytes? path-string?)]
                             [#:medium medium (or/c 'direct 'file 'temp-file 'shm) 'direct]
                             [#:compression compression (or/c #f 'zlib) #f]
                             [#:offset offset (or/c #f exact-nonnegative-integer?) #f]
                             [#:size size (or/c #f exact-positive-integer?) #f])
         kitty-payload?]{
Keyword constructor for @racket[kitty-payload].
}

@defparam[current-kitty-graphics? on? boolean?]{
Whether kitty graphics were detected (or forced) for the current session. Set
by @racket[probe-kitty-graphics!] and restored by @racket[tui-exit-kitty].
}

@defproc[(kitty-graphics-supported?) boolean?]{
True when @racket[current-kitty-graphics?] is true.
}

@defparam[current-kitty-unicode-placeholders? on? boolean?]{
Whether the terminal reported the Unicode-placeholder feature (@tt{U=1}).
}

@defproc[(kitty-unicode-placeholders-supported?) boolean?]{
True when both graphics and Unicode placeholders are available.
}

@defproc[(probe-kitty-graphics! [#:in in input-port? (current-input-port)]
                                [#:out out output-port? (current-output-port)]
                                [#:timeout timeout real? 0.30]
                                [#:idle idle real? 0.05])
         boolean?]{
Sends the basic graphics query and the Unicode-placeholder feature query
@tt{a=q,i=31,e=T,U=1}, then sets @racket[current-kitty-graphics?] and
@racket[current-kitty-unicode-placeholders?] from the replies. Must run in raw
mode before the application event loop starts. Returns whether basic graphics
support was detected, and @racket[#f] on error.
}

@defstruct*[kitty-placement ([image-id exact-positive-integer?]
                             [placement-id exact-positive-integer?]
                             [rows (or/c exact-positive-integer? #f)]
                             [columns (or/c exact-positive-integer? #f)]
                             [kind (or/c 'image 'unicode)])]{
One placement of an image, as recorded by the cache. @racket[kind] is
@racket['image] for a normal placement and @racket['unicode] for a virtual
placement used by Unicode placeholders.
}

@defstruct*[kitty-image-cache ([images hash?]
                               [placements hash?]
                               [next-placement-id exact-positive-integer?])
            #:mutable #:transparent]{
The per-session transmission and placement cache. @racket[images] maps an image
id to a @racket[kitty-image]; @racket[placements] maps
@racket[(cons image-id placement-id)] to a @racket[kitty-placement].
}

@defparam[current-kitty-image-cache cache kitty-image-cache?]{
The cache used by the output functions. @racket[tui-init-kitty] installs a
fresh cache and @racket[tui-exit-kitty] restores the previous one.
}

@defproc[(make-kitty-image-cache) kitty-image-cache?]{
Creates an empty cache.
}

@defproc[(kitty-cache-clear! [cache kitty-image-cache? (current-kitty-image-cache)]) void?]{
Empties @racket[cache] without sending anything to the terminal.
}

@defproc[(kitty-cache-empty? [cache kitty-image-cache? (current-kitty-image-cache)]) boolean?]{
True when no image and no placement is cached.
}

@defproc[(kitty-cache-image [image-id exact-positive-integer?]
                            [cache kitty-image-cache? (current-kitty-image-cache)])
         (or/c kitty-image? #f)]
@defproc[(kitty-cache-placement [image-id exact-positive-integer?]
                                [placement-id exact-positive-integer?]
                                [cache kitty-image-cache? (current-kitty-image-cache)])
         (or/c kitty-placement? #f)]
@defproc[(kitty-cache-placements [cache kitty-image-cache? (current-kitty-image-cache)])
         (listof kitty-placement?)]
Cache queries.

@defproc[(put-kitty-graphics-command [control string?]
                                     [payload bytes?]
                                     [#:force? force? boolean? #f])
         boolean?]{
Formats and writes one graphics command. Returns @racket[#f] without writing
when graphics are unavailable and @racket[force?] is @racket[#f].
}

@defproc[(kitty-place-image [img kitty-image?]
                            [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                            [#:columns columns (or/c exact-positive-integer? #f) #f]
                            [#:rows rows (or/c exact-positive-integer? #f) #f]
                            [#:force? force? boolean? #f])
         (or/c kitty-placement? #f)]{
Transmits @racket[img] if the cache does not already hold that exact image,
then places it at the current cursor position. Returns the placement, or
@racket[#f] when graphics are unavailable and @racket[force?] is @racket[#f].
}

@defproc[(kitty-place-image-at [row exact-nonnegative-integer?]
                               [col exact-nonnegative-integer?]
                               [img kitty-image?]
                               [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                               [#:columns columns (or/c exact-positive-integer? #f) #f]
                               [#:rows rows (or/c exact-positive-integer? #f) #f]
                               [#:force? force? boolean? #f])
         (or/c kitty-placement? #f)]{
Like @racket[kitty-place-image], but first moves the cursor to
@racket[row]x@racket[col].
}

@defproc[(put-kitty-image [img kitty-image?]
                          [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                          [#:columns columns (or/c exact-positive-integer? #f) #f]
                          [#:rows rows (or/c exact-positive-integer? #f) #f]
                          [#:force? force? boolean? #f])
         boolean?]
@defproc[(put-kitty-image-at [row exact-nonnegative-integer?]
                             [col exact-nonnegative-integer?]
                             [img kitty-image?]
                             [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                             [#:columns columns (or/c exact-positive-integer? #f) #f]
                             [#:rows rows (or/c exact-positive-integer? #f) #f]
                             [#:force? force? boolean? #f])
         boolean?]
Boolean-returning variants of @racket[kitty-place-image] and
@racket[kitty-place-image-at].

@defproc[(kitty-placement-delete [image-id exact-positive-integer?]
                                 [placement-id exact-positive-integer?]
                                 [#:force? force? boolean? #f])
         boolean?]
@defproc[(kitty-image-delete [id exact-positive-integer?]
                             [#:force? force? boolean? #f])
         boolean?]
@defproc[(kitty-image-delete-all [#:force? force? boolean? #f]) boolean?]
Delete one placement (@tt{d=i}, keeping the image data), one image and all of
its placements (@tt{d=I}), or every image (@tt{d=A}, which also clears the
cache).

@racketblock[
;; First call: a=t transmit + a=p place. Second call: only a=p.
(put-kitty-image img)
(put-kitty-image img)

;; Explicit placement id; reusing it replaces the previous placement.
(kitty-place-image img #:placement-id 7)
(kitty-place-image-at 5 10 img #:placement-id 7)

;; Scaled placement
(put-kitty-image-at 5 10 img #:columns 24 #:rows 8)

(kitty-cache-image 1)
(kitty-cache-placement 1 7)
(kitty-cache-placements)
(kitty-cache-empty?)

(kitty-placement-delete 1 7)   ; d=i, keep image data
(kitty-image-delete 1)         ; d=I, delete image and placements
(kitty-image-delete-all)       ; d=A, also clears the cache
]

Images are cached by id. Reusing the same id with identical data avoids
retransmission; changing the data retransmits and invalidates that id's cached
placements. @tt{a=t} and @tt{a=p} use @tt{q=2} so the terminal does not send
acknowledgements into the input stream.

@subsection[#:tag "kitty-decoders"]{Bring your own decoder}

@tt{tui/kitty} deliberately contains no image decoder. Kitty itself accepts only
the following payloads, and this library forwards them unchanged, so whatever
your image library produces can be handed over directly if it fits one of these
shapes:

@tabular[#:sep @hspace[1]
  (list (list @bold{format} @bold{kitty key} @bold{payload layout} @bold{size keys})
        (list @racket['rgb]      @tt{f=24}  "3 bytes per pixel, R,G,B, row-major" "s, v required")
        (list @racket['rgba]     @tt{f=32}  "4 bytes per pixel, R,G,B,A, row-major, straight (non-premultiplied) alpha" "s, v required")
        (list @racket['indexed]  @tt{f=8}   "1 byte palette index per pixel" "s, v required")
        (list @racket['indexed-alpha] @tt{f=16} "1 byte index + 1 byte alpha per pixel" "s, v required")
        (list @racket['png]      @tt{f=100} "a complete PNG file" "s, v optional"))]

Rules for a zero-conversion hand-off:

@itemlist[
  @item{No stride or row padding: exactly
        @math{width x height x bytes-per-pixel} bytes, packed.
        Crop or repack yourself if the source buffer is padded.}
  @item{Rows go top to bottom, pixels left to right; there is no flip.}
  @item{Colors are sRGB, and alpha is @emph{straight}, not premultiplied.}
  @item{Bytes are in RGB/RGBA order. Buffers in ARGB, BGRA, BGR or float form
        must be reordered by the caller.}
  @item{Pixels are 8 bits per channel; HDR/float content must be converted
        before it reaches this API.}
]

Racket libraries that decode into one of these shapes:

@tabular[#:sep @hspace[1]
  (list (list @bold{library} @bold{what it gives you} @bold{hand-off})
        (list @racketmodname[racket/draw]
              @elem{@racket[read-bitmap] decodes PNG, JPEG, GIF, BMP, XBM and XPM;
                    @tt{get-argb-pixels} on a @racket[bitmap%] returns ARGB with
                    straight alpha by default; @tt{save-file} writes PNG}
              @elem{pass a PNG path as @racket['png]; or move A behind RGB and
                    pass @racket['rgba]})
        (list @racket[pict]
              @elem{@racket[pict->argb-pixels] returns four bytes per pixel
                    (A, R, G, B)}
              @elem{rotate A to the end and pass @racket['rgba]})
        (list @racketmodname[images/flomap]
              @elem{@racket[bitmap->flomap] returns ARGB floats with the color
                    channels multiplied by alpha}
              @elem{unpremultiply and quantize to 8 bits yourself, or pass a PNG
                    file})
        (list @racketmodname[2htdp/image]
              @elem{@racket[bitmap/file] loads an image file;
                    @racket[image->color-list] gives per-pixel color objects}
              @elem{pass the PNG file path as @racket['png]})
        (list @elem{@tt{tiff} (catalog package)}
              @elem{FFI to libtiff; decodes any TIFF to RGBA pixels}
              @elem{pass the RGBA buffer as @racket['rgba]})
        (list @elem{@tt{riff} (catalog package)}
              @elem{FFI to libFLIF}
              @elem{pass decoded pixels as @racket['rgba]})
        (list @elem{@tt{opencv} (catalog package)}
              @elem{FFI to OpenCV (@tt{cv::Mat} pixel buffers)}
              @elem{pass RGB/RGBA buffers directly})
        (list @elem{@tt{png-image} (catalog package)}
              @elem{inspects and edits PNG chunks (not a pixel decoder)}
              @elem{pass the PNG bytes as @racket['png]}))]

Nothing in this list is a dependency of @tt{tui}. The zero-conversion paths
cover most cases:

@racketblock[
;; 1. The terminal reads the file itself (t=f); we never open it.
(put-kitty-image
 (kitty-image 1 #f #f 'png
              (make-kitty-payload "/tmp/frame.png" #:medium 'file)))

;; 2. The caller already has RGBA bytes (e.g. from the tiff package).
(put-kitty-image
 (kitty-image 2 640 480 'rgba rgba-bytes))

;; 3. The caller compressed the bytes itself; we only add o=z.
(put-kitty-image
 (kitty-image 3 640 480 'rgba
              (make-kitty-payload zlib-bytes #:compression 'zlib)))
]

@racket[o=z] means RFC 1950 ZLIB (two-byte header plus an Adler-32 trailer),
not raw RFC 1951 deflate. In the main distribution, @racketmodname[file/gzip]'s
@racket[deflate] produces raw deflate without the ZLIB wrapper, so it cannot be
passed directly; use a ZLIB-capable library. This library does not add,
strip or verify the wrapper.

@racket['indexed] and @racket['indexed-alpha] require kitty 0.50.0 or newer;
@racket[probe-kitty-graphics!] only checks the basic graphics query, so treat
these formats as opt-in for recent terminals.

@subsection{Unicode placeholders}

Unicode placeholders require graphics support and the terminal's
@tt{U=1} feature.

@defproc[(kitty-place-unicode-image [img kitty-image?]
                                    [rows exact-positive-integer?]
                                    [columns exact-positive-integer?]
                                    [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                                    [#:force? force? boolean? #f])
         (or/c kitty-placement? #f)]{
Transmits @racket[img] if needed and creates an invisible virtual placement
(@tt{a=p} with @tt{U=1}) sized @racket[rows]x@racket[columns]. Returns that
placement, or @racket[#f] when Unicode placeholders are unavailable and
@racket[force?] is @racket[#f].
}

@defproc[(put-kitty-unicode-placeholder-at [row exact-nonnegative-integer?]
                                           [col exact-nonnegative-integer?]
                                           [img kitty-image?]
                                           [rows exact-positive-integer?]
                                           [columns exact-positive-integer?]
                                           [#:placement-id placement-id (or/c exact-positive-integer? #f) #f]
                                           [#:background background (or/c #f byte? (list/c byte? byte? byte?)) #f]
                                           [#:force? force? boolean? #f])
         boolean?]{
Creates (or reuses) the matching virtual placement and writes a
@racket[rows]x@racket[columns] block of placeholder cells starting at
@racket[row]x@racket[col]. @racket[background] is @racket[#f] (transparent), a
256-color index, or an @racket[(list r g b)]. Returns @racket[#t] when output
was produced.
}

@defproc[(format-kitty-unicode-placeholder [image-id exact-positive-integer?]
                                           [placement-id (or/c exact-positive-integer? #f)]
                                           [rows exact-positive-integer?]
                                           [columns exact-positive-integer?]
                                           [#:row row (or/c exact-nonnegative-integer? #f) #f]
                                           [#:col col (or/c exact-nonnegative-integer? #f) #f]
                                           [#:color-mode color-mode (or/c 'truecolor '256 '16) 'truecolor]
                                           [#:background background (or/c #f byte? (list/c byte? byte? byte?)) #f])
         bytes?]{
Returns the SGR setup plus the placeholder text as bytes without writing them.
When @racket[row] and @racket[col] are given, each row is preceded by a cursor
move; when they are omitted, the caller is responsible for positioning. Color
mode limits which image/placement ids fit: 24 bits in truecolor, 8 bits in
256/16-color mode.
}

@defthing[kitty-placeholder-char string?]{
The Unicode placeholder character @tt{U+10EEEE}.
}

@defproc[(kitty-placeholder-diacritic [n exact-nonnegative-integer?]) char?]{
Returns the combining diacritic that encodes index @racket[n] (@racket[0] to
@racket[296]) in a placeholder cell.
}

@racketblock[
;; Transmit, create a virtual placement, and draw a 2x3 placeholder block.
(put-kitty-unicode-placeholder-at
 5 10 img 2 3
 #:placement-id 7
 #:background #f)

;; Only create the virtual placement.
(kitty-place-unicode-image img 2 3 #:placement-id 7)
]

Placeholder cells use @tt{U+10EEEE}. Row/column and the high image-id byte are
encoded with combining diacritics; the image id is written as the foreground
color and the placement id as the underline color. In truecolor mode the low 24
bits of the image id use RGB and the high byte uses a third diacritic; in
256/16-color mode ids are limited to 8 bits. @racket[rows] and
@racket[columns] are limited to 297 by the diacritic table.

@subsection{Low-level formatters}

Byte-level helpers for applications that build their own APC commands. None of
them write to the terminal; the @tt{put-*} / @tt{kitty-*} functions above call
them.

@defproc[(format-kitty-graphics-command [control string?] [payload bytes?])
         (listof bytes?)]{
Base64-encodes @racket[payload], splits it into 4096-byte chunks and returns one
APC (@tt{ESC _ G ... ESC \}) per chunk, with @tt{m=1} on every chunk but the
last. @racket[control] is prefixed to the first chunk; it must not contain
@tt{m}. An empty payload still produces one command.
}

@defproc[(format-kitty-graphics-query) (listof bytes?)]{
The recommended capability query (a 1x1 RGB image plus @tt{a=q}).
}

@defproc[(format-kitty-graphics-delete [id exact-positive-integer?]) (listof bytes?)]
@defproc[(format-kitty-graphics-delete-all) (listof bytes?)]
Delete one image (@tt{d=I}) or all images (@tt{d=A}).

@defproc[(format-kitty-image [img kitty-image?]
                             [#:cursor-move? cursor-move? boolean? #f]
                             [#:quiet? quiet? boolean? #t])
         (listof bytes?)]{
Transmit-and-display (@tt{a=T}). By default the cursor is not moved (@tt{C=1})
and terminal replies are suppressed (@tt{q=2}).
}

@defproc[(format-kitty-transmit [img kitty-image?] [#:quiet? quiet? boolean? #t])
         (listof bytes?)]{
Transmit only (@tt{a=t}), for later use with @racket[format-kitty-place].
}

@defproc[(format-kitty-place [image-id exact-positive-integer?]
                             [placement-id (or/c exact-positive-integer? #f)]
                             [#:columns columns (or/c exact-positive-integer? #f) #f]
                             [#:rows rows (or/c exact-positive-integer? #f) #f]
                             [#:x x (or/c exact-integer? #f) #f]
                             [#:y y (or/c exact-integer? #f) #f]
                             [#:z z (or/c exact-integer? #f) #f]
                             [#:cursor-move? cursor-move? boolean? #f]
                             [#:quiet? quiet? boolean? #t])
         (listof bytes?)]{
Place an already-transmitted image (@tt{a=p}), optionally scaled to
@racket[columns]x@racket[rows] cells. @racket[placement-id] may be @racket[#f]
to let the terminal assign one.
}

@defproc[(format-kitty-virtual-placement [image-id exact-positive-integer?]
                                          [placement-id (or/c exact-positive-integer? #f)]
                                          [columns exact-positive-integer?]
                                          [rows exact-positive-integer?]
                                          [#:quiet? quiet? boolean? #t])
         (listof bytes?)]{
The invisible virtual placement (@tt{a=p,U=1}) that Unicode placeholders refer
to.
}

@defproc[(format-kitty-delete-placement [image-id exact-positive-integer?]
                                        [#:placement-id placement-id (or/c exact-positive-integer? #f) #f])
         (listof bytes?)]{
Delete the placement(s) of one image while keeping its data (@tt{a=d,d=i}).
}

@defthing[format-kitty-feature-query bytes?]{
The Unicode-placeholder feature query @tt{a=q,i=31,e=T,U=1}.
}

@defproc[(kitty-unicode-feature-reply? [raw bytes?]) boolean?]{
True when @racket[raw] looks like a reply to @racket[format-kitty-feature-query]
(that is, it contains @tt{e=T} and @tt{U=1}).
}

@subsection{Demos and limitations}

@racketblock[
racket demo/kitty-input.rkt
racket demo/kitty-graphics.rkt
]

@tt{demo/kitty-input.rkt} shows raw/event/callback layers, kitty event types,
all modifiers and a scrollable log. @tt{demo/kitty-graphics.rkt} shows a normal
placement and a Unicode-placeholder rendering.

Known limitations: no built-in image decoder (see @secref{kitty-decoders}); no
animation frames or relative placements; 256/16-color Unicode placeholders have
a small id space; tmux/screen does not automatically enable the kitty keyboard
protocol; @tt{tui/char} does not emulate the kitty byte stream.

@section{Implementation notes}

The @tt{termios} struct layout and flag constants in
@tt{base/terminal/base.rkt} are hardcoded (previously generated by compiling
a C program). The values come from the kernel's @tt{asm-generic/termbits.h}
and are identical across mainstream Linux architectures (x86, arm, aarch64,
riscv, ppc, mips, sparc). @tt{TERMIOS-SIZE} is fixed at 60, which is safe for
both glibc and musl. The only exception is the alpha architecture, which is
not supported.
