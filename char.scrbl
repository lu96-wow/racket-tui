#lang scribble/manual

@(require (for-label "char.rkt"))

@title{Character Backend (@tt{tui/char})}
@author["lu96-wow"]

@defmodule[tui/char]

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

@section{How it works}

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

@section{Grid output, cursor and attributes}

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

@section{Scripted input and event loops}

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

@section{Frames and bounded runs}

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

@section{Related entry points}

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

