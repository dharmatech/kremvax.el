# kremvax.el

An Emacs client for [Kremvax](https://github.com/dharmatech/kremvax),
Usenet-style threaded discussions on Nostr: groups in a hierarchy such
as `comp.lang.lisp`, real nested threads, local-first reading, and
trust that keeps one person with a thousand keys from drowning out
everyone else.

**Early alpha.** Seven of the eight phases of the first version are
done: the groups you follow, a group's threads, reading a thread,
trusting and muting from Emacs, writing, Browse, and People. The
release comes next.
See [the design](docs/design.md).

kremvax.el is a thin front end. It runs the `kremvax` command with
`--json` for each action and draws what it prints; it has no Nostr code
of its own. Trust, reading modes and what to hide are all decided by
Kremvax, in Rust.

## What it does so far

- **`M-x kremvax`:** the groups you follow, with their unread posts
  and what the reading mode hides. Offers to make an identity if you
  have none.
- **A group's threads:** who started each one, with Kremvax's trust
  marks: `✓`, `✓ via bob`, `✗` for someone you don't trust, and `!`
  for someone using the name of a person you trust under another key.
  The threads of people you don't know, and the threads you muted, are
  folded at the end.
- **A thread:** the whole discussion in one buffer, laid out by the
  reading mode. Runs of posts by people you don't know fold into one
  line, a muted person's post keeps its place as one line, and the
  posts you hadn't read say `new`. Replies wrap under their own post.
- **Trust and mute** on the post at point, or the thread on the line:
  `t` to trust its author, `x` to mark them as someone you don't
  trust, `m` to mute them, and `M` to mute the thread. Pressed again,
  each undoes it. If you trust someone with the name of a person you
  already trust, you are warned.
- **Writing:** `a` starts a new thread, and in a thread `f` or `r`
  replies to the post at point, or `F` or `R` quoting it, as in Gnus.
  The draft opens in a buffer of its own, where `C-c C-c` sends it and
  `C-c C-k` throws it away. Your post shows at once, says `not sent
  yet` until a sync sends it, and a sync starts as soon as you send.
  `D` deletes a post of yours.
- **Browse,** with `B`: every group seen on your relays, as a tree of
  names such as `comp.lang.lisp`, with the threads and posts of the
  last 30 days and how many people post there. `TAB` folds and unfolds a branch, `RET` looks into
  a group without subscribing, and `u` subscribes. The first time, it
  scans your relays in the background, and `S` scans again.
- **People,** with `T`: the people you trust, the people you trust
  through them and through whom, the people you don't trust, and the
  people and threads you muted. On each line, `t`, `x`, `m` and `M`
  undo what put it there, as they act on a post. `T` there trusts
  someone by the `npub` they gave you, or by name; a name two people
  use asks which key you were given. `+` and `-` change how far your
  trust spreads.
- **Gnus's keys:** `n` and `p` to what is unread, `^` to a post's
  parent, and `SPC` to read on through every thread with unread posts,
  then on to the next group.
- **Syncing in the background,** with `g`, when it starts, and after
  you post. You can go on reading while it syncs or scans.

Press `?` in any Kremvax buffer for its keys; a draft shows its own
in its header line.

## What you need

- **Emacs 29.1 or later.**
- **Kremvax 0.1.0-alpha.8 or later,** for its command-line tool
  `kremvax`. It is built from source, on Linux or macOS:

  ```sh
  git clone https://github.com/dharmatech/kremvax
  cd kremvax
  cargo install --path crates/kremvax-cli
  ```

  That puts `kremvax` in `~/.cargo/bin`. If Emacs can't find it there,
  set `kremvax-program` to its full path.

## Installing

With Emacs 29 or later:

```text
M-x package-vc-install RET https://github.com/dharmatech/kremvax.el RET
```

Or clone this repository and put it on your `load-path`:

```elisp
(add-to-list 'load-path "~/src/kremvax.el")
(require 'kremvax)
```

Then `M-x kremvax`.

## Trying it without going public

Anything posted to a public relay can be read by anyone. When
kremvax.el makes an identity, it asks whether to use the public relays
or one you name.

To try everything privately, the [walkthroughs](docs/walkthroughs/)
run a relay on your own machine, fill it with sample people and
groups, a flood of a thousand strangers and someone copying a trusted
person's name, and use a home under `/tmp`. Each says what to type and
what you should see. They expect the Kremvax repository in
`~/src/kremvax`.

`kremvax-home` points kremvax.el at another Kremvax home, as `--home`
does for the command.

## An invitation

This client is a demonstration, and an invitation to the Emacs
community. Kremvax's main client is its graphical one; this one aims
near it for its first version. Forks are welcome,
and so are other Emacs clients: one with Nostr in Elisp, or a
Gnus backend (`nnkremvax`). The `--json` output it relies on is
described in Kremvax's
[docs/json-output.md](https://github.com/dharmatech/kremvax/blob/main/docs/json-output.md),
and only grows by additions.

Bugs and ideas are welcome as issues here.

## Developing

```sh
make all
```

byte-compiles `kremvax.el` with warnings as errors, runs `checkdoc`,
and runs the tests. The tests run a stand-in for the `kremvax` program
that prints JSON recorded from Kremvax, so they need neither Rust nor
a relay.

## License

GPL-3.0-or-later. Kremvax itself is MIT OR Apache-2.0; kremvax.el only
runs the `kremvax` program.
