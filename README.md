# kremvax.el

An Emacs client for [Kremvax](https://github.com/dharmatech/kremvax),
Usenet-style threaded discussions on Nostr: groups in a hierarchy such
as `comp.lang.lisp`, real nested threads, local-first reading, and
trust that keeps one person with a thousand keys from drowning out
everyone else.

**Alpha.** Version 0.1.0-alpha13 is the whole of the first version (the
groups you follow, a group's threads, reading a thread, trusting and
muting, writing, Browse, and People), with the first seven of the
features Kremvax has gained since: mentions, replies to you, likes, likes
of your posts, relays that missed a post, folding older quotes, and a tree
view of a thread. Kremvax itself is alpha too, so expect changes. See
[the design](docs/design/design.md).

![kremvax.el in Emacs: a group's threads above one of its threads](docs/screenshot.png)

*A group's threads above one of them, made with Kremvax's sample
people on a local relay: `✓` for people you trust, `✓ via` for people
you trust through them, `!` for a copy of a trusted person's name, a
muted person's post as one line, and runs of posts from people you
don't know folded away.*

kremvax.el is a thin front end. It runs the `kremvax` command with
`--json` for each action and draws what it prints; it has no Nostr code
of its own. Trust, reading modes and what to hide are all decided by
Kremvax, in Rust.

## What it does

- **`M-x kremvax`:** the groups you follow, with their unread posts
  and what the reading mode hides. Offers to make an identity if you
  have none.
- **Replies to you,** on the first line, or with `R`: who answered one
  of your posts, posted in a thread you started, or mentioned you, in
  any group, whether you follow it or not. `RET` opens the reply in its
  thread, and `SPC` reads on through the others. Each sync says how
  many are new.
- **Likes of your posts,** on the second line, or with `L`: which of
  your posts people like, in any group, and who, the latest like first.
  A dot marks the posts with new likes, and each sync says how many
  there are. `RET` opens the post in its thread, and `t`, `x` and `m`
  trust or mute someone who likes it.
- **A group's threads:** who started each one, with Kremvax's trust
  marks: `✓`, `✓ via bob`, `✗` for someone you don't trust, and `!`
  for someone using the name of a person you trust under another key.
  The threads of people you don't know, and the threads you muted, are
  folded at the end.
- **A thread:** the whole discussion in one buffer, laid out by the
  reading mode. Runs of posts by people you don't know fold into one
  line, a muted person's post keeps its place as one line, and the
  posts you hadn't read say `new`. Replies wrap under their own post.
  A long quote inside a quote folds into `(older quotes: RET shows
  them)`, so a reply to a reply doesn't bury what is new in it. `RET`
  anywhere in the post opens it, or a click on what is folded.
  Someone a post mentions shows by name, such as `@nooga ✓`, and `W`
  there copies their `npub`.
- **A thread as a tree:** `T` in a thread switches to one line for each
  post, above the post you are reading: who answered whom, how each post
  starts, and a dot on the new ones. `n`, `p`, `N`, `P`, `^`, `RET` and a
  click show a post, and `SPC` reads on through the new ones. Only the post
  you see is marked read. The keys work in both windows. Threads you open
  later show in the view you used last, and
  `(setq kremvax-thread-view 'tree)` in your init file has Emacs start with
  the tree.
- **Likes:** a heart after a post's date says how many people like it,
  and is filled if you do. `l` likes the post at point, or takes your
  like back, and `L` says who likes it. Likes are public. Those of
  people you muted, or whose posts the reading mode hides, don't count.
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
  `C` deletes a post of yours, as Gnus cancels an article.
- **Mentioning people:** in a draft, `@nooga` mentions the nooga you
  trust, and a pasted `npub` mentions anyone. They are told, whatever
  groups they follow. After you send, kremvax.el says whom you
  mentioned, and which names matched nobody you trust.
- **Browse,** with `B`: every group seen on your relays, as a tree of
  names such as `comp.lang.lisp`, with the threads and posts of the
  last 30 days and how many people post there. `TAB` folds and unfolds a branch, `RET` looks into
  a group without subscribing, and `u` subscribes. The first time, it
  scans your relays in the background, and `S` scans again. A sync
  brings only the new posts of groups you follow, so in any other group
  `S` looks for them.
- **People,** with `T`: you at the top (your name and npub, with `W`
  to copy it, where your secret key and config are, your relays, and
  which Kremvax and kremvax.el are running), then the people you trust,
  the people you trust through them and through whom, the people you
  don't trust, and the people and threads you muted. On each line, `t`, `x`, `m` and `M`
  undo what put it there, as they act on a post. `T` there trusts
  someone by the `npub` they gave you, or by name; a name two people
  use asks which key you were given. `+` and `-` change how far your
  trust spreads.
- **Gnus's keys:** `n` and `p` to what is unread, `^` to a post's
  parent, and `SPC` to read on through every thread with unread posts,
  then on to the next group. Replies to you counts as the first one.
- **Syncing in the background,** with `g`, when it starts, and after
  you post or like a post. You can go on reading while it syncs or scans.
  When it ends, it says how many new posts there are to read.
  With `(setq kremvax-sync-interval 5)` in your init file, it also syncs
  every five minutes. Such a sync speaks up only when it brings new
  replies, mentions or likes for you, and only once you pause.
- **Relays that missed a post:** when one of your relays is down, or
  refuses what you wrote while another takes it, the sync says so, and
  says when a relay has caught up. `M-x kremvax-sync-details` shows what
  each relay still lacks, and why. Kremvax keeps offering it for a week.

Press `?` in any Kremvax buffer for its keys; a draft shows its own
in its header line.

## What you need

- **Emacs 29.1 or later.**
- **Kremvax 0.1.0-alpha.21 or later,** for its command-line tool
  `kremvax`. On Linux, with a 64-bit Intel or AMD computer, download
  `kremvax-VERSION-linux-x86_64.tar.gz` from Kremvax's
  [releases page](https://github.com/dharmatech/kremvax/releases),
  then:

  ```sh
  tar xzf kremvax-*-linux-x86_64.tar.gz
  install -Dm755 -t ~/.local/bin kremvax-*-linux-x86_64/kremvax
  ```

  [Installing Kremvax](https://github.com/dharmatech/kremvax/blob/main/docs/installing/README.md)
  says which distributions it runs on, and how to check that the
  download is genuine.

  On a Mac, or for the newest code, build it from source with Rust,
  which puts it in `~/.cargo/bin`:

  ```sh
  git clone https://github.com/dharmatech/kremvax
  cd kremvax
  cargo install --path crates/kremvax-cli
  ```

  If Emacs can't find `kremvax`, set `kremvax-program` to its full
  path. `M-x kremvax-version` says which `kremvax` kremvax.el found,
  and its version.

  Kremvax's Flatpak won't do: it has only the graphical client, and
  keeps its key and posts apart from the ones kremvax.el uses.

## Installing

kremvax.el isn't on MELPA yet. With Emacs 29 or later:

```text
M-x package-vc-install RET https://github.com/dharmatech/kremvax.el RET
```

`M-x package-vc-upgrade RET kremvax RET` fetches what's new later. Or,
with `use-package` on Emacs 30 or later:

```elisp
(use-package kremvax
  :vc (:url "https://github.com/dharmatech/kremvax.el"))
```

That installs the latest release; add `:rev :newest` for the latest
commit, which `package-vc-upgrade` can then update. A release can't be
updated that way: Emacs checks out the release's commit rather than a
branch, and `package-vc-upgrade` runs `git pull`, which needs one. To
move to a newer release, `M-x package-delete RET kremvax RET` and
restart Emacs; `use-package` then installs the latest release again.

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

To try everything privately, [the tour](docs/walkthroughs/2026-12-18-tour.md)
runs a relay on your own machine, fills it with sample people and
groups, a flood of a thousand strangers and someone copying a trusted
person's name, and uses a home under `/tmp`. It installs kremvax.el
into an Emacs of its own, then goes through every screen, saying what
to type and what you should see. The other
[walkthroughs](docs/walkthroughs/) go deeper into each part. They
expect the Kremvax repository in `~/src/kremvax`.

`kremvax-home` points kremvax.el at another Kremvax home, as `--home`
does for the command.

## Your secret key

Your identity is a Nostr key pair. The `kremvax` program keeps its
secret half in a file named `secret.key`, which only you can read:

- Linux: `~/.local/share/kremvax/secret.key` (under `$XDG_DATA_HOME`
  when that is set)
- macOS: `~/Library/Application Support/kremvax/secret.key`
- With `kremvax-home` or `KREMVAX_HOME` set: `data/secret.key` in that
  folder

The You section at the top of People (`T`) says where yours is, and
so does `M-x kremvax-whoami`, in one line. Right after kremvax.el makes
your identity, the groups buffer says so too.

The file holds your `nsec1…` key on one line, the form other Nostr
clients take, so you can use the same identity there. Whoever has it
can post as you: keep a backup, and never share it. The Kremvax GUI
uses the same files, so it is the same identity there too.

## An invitation

This client is a demonstration, and an invitation to the Emacs
community. Kremvax's main client is its graphical one; this one does
what you'd do there every day, and leaves the rest (relays, your
profile, importing a key) to the `kremvax` command. Forks are welcome,
and so are other Emacs clients: one with Nostr in Elisp, or a Gnus
backend (`nnkremvax`). The `--json` output it relies on is
described in Kremvax's
[docs/json-output.md](https://github.com/dharmatech/kremvax/blob/main/docs/json-output.md),
and only grows by additions.

Bugs and ideas are welcome as issues here.

## Developing

```sh
make all
```

byte-compiles `kremvax.el` and its tests with warnings as errors, runs
`checkdoc` on both, and runs the tests. The tests run a stand-in for
the `kremvax` program that prints JSON recorded from Kremvax, so they
need neither Rust nor a relay. CI runs them on Emacs 29.1, 29.4, 30.1
and 30.2.

```sh
make lint
```

runs [package-lint](https://github.com/purcell/package-lint), which
isn't built into Emacs: the first time, it fetches it from MELPA into
`.lint/`.

## License

GPL-3.0-or-later. Kremvax itself is MIT OR Apache-2.0; kremvax.el only
runs the `kremvax` program.
