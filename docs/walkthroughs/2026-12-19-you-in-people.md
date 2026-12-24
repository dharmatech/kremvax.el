# Walkthrough: you, in People

> A journal entry, not kept up to date (see [README](README.md)).
> Written 2026-12-19 for kremvax.el on top of `0322015` (0.1.0-alpha4),
> before the change was committed, with Kremvax v0.1.0-alpha.9. Linux.

`M-x kremvax-whoami` put three wrapped lines in the echo area, gone at
the next key, and nothing in Emacs said which Kremvax it was running.
This change, [designed here](../design/you-in-people.md), puts you at the top
of People (`T`): your name and whole npub, which `W` copies, where your
secret key and config are, your relays, and the versions of Kremvax
and kremvax.el. `M-x kremvax-whoami` fits on one line, and the new
`M-x kremvax-version` says which versions are running, and where
kremvax.el found `kremvax`.

It takes about fifteen minutes. You need Emacs 29.1 or later, and the
Kremvax repository in `~/src/kremvax`.

## 1. Get ready

In the Kremvax repository, at v0.1.0-alpha.9, build the command and the
examples:

```bash
cd ~/src/kremvax
git describe --tags
cargo build -p kremvax-cli
cargo build -p kremvax-client --examples
```

**You should see** `v0.1.0-alpha.9`, then the builds finish.

In a first terminal, in `~/src/kremvax`, start a relay on your machine:

```bash
target/debug/examples/local-relay 7780
```

**You should see** `Relay running at ws://127.0.0.1:7780. Press Ctrl-C
to stop.` Leave it running.

Everything else happens in a second terminal. Go to the repository,
put the build on your `PATH`, and give this session a home of its own:

```bash
cd ~/src/kremvax
export PATH="$HOME/src/kremvax/target/debug:$PATH"
export KREMVAX_HOME=/tmp/kremvax-walkthrough/alice
kremvax --version
```

**You should see** `kremvax 0.1.0-alpha.9`.

## 2. Start Emacs with kremvax.el

From the second terminal, so that Emacs gets its `PATH` and
`KREMVAX_HOME`:

```bash
emacs -Q -L ~/src/kremvax.el -l kremvax &
```

**You should see** a plain Emacs with `*scratch*`.

## 3. A new identity

`M-x kremvax RET`, then:

1. Press `n`. At `Your name, as others will see it:` type `alice RET`.
2. At the question about relays, press `o`, for another.
3. At `Relay (such as ws://127.0.0.1:7777):` type
   `ws://127.0.0.1:7780 RET`.

**You should see** the `*kremvax*` buffer with `You follow no groups
yet.`, and under it where your secret key is, as in 0.1.0-alpha4.

## 4. Who you are, in one line

`M-x kremvax-whoami RET`. **You should see** in the echo area, on one
line:

```text
You are alice (npub1…); secret key in /tmp/kremvax-walkthrough/alice/data/secret.key
```

with your npub shortened, such as `npub16vsfj6…jn09`. Emacs may also
show, for two seconds, that `M-x kr-wh` is a shorter way to type the
command.

## 5. Which versions are running

`M-x kremvax-version RET`. **You should see:**

```text
kremvax.el 0.1.0-alpha4, Kremvax 0.1.0-alpha.9, ~/src/kremvax/target/debug/kremvax
```

kremvax.el's version comes from its `Version:` line, which says
0.1.0-alpha4 until this change is released. The path is the `kremvax`
that kremvax.el runs: the build, since it comes first on your `PATH`.

## 6. You, in People

In `*kremvax*`, press `T`. **You should see** a new first section:

```text
You
   Name         alice
   Public key   npub1…
   Secret key   /tmp/kremvax-walkthrough/alice/data/secret.key: keep a backup, and never share it
   Config       /tmp/kremvax-walkthrough/alice/config.toml
   Relays       ws://127.0.0.1:7780
   Kremvax      0.1.0-alpha.9, ~/src/kremvax/target/debug/kremvax
   kremvax.el   0.1.0-alpha4
```

with your whole npub, then the four parts People had before, each
saying it is empty. Press `n`. **You should see** `No more people or
threads`: `n` and `p` move between people, not over your own lines.

## 7. Copying your npub

`C-s Public key RET` to go to your Public key line, then `W`. **You
should see** `Copied your npub, npub1…`, and `C-y` in any buffer pastes
it. Press `t` on the same line. **You should see** `No one on this
line`: the keys for trust and mutes don't act on you.

## 8. A change made elsewhere

In the terminal:

```bash
kremvax profile set --name "Alice Liddell"
```

In People, press `g`. **You should see** `Synced: 0 new, 1 sent`, and
the Name line now says `Alice Liddell`. People draws you from Kremvax
each time it redraws, so changes made in the terminal or the GUI show
up.

## 9. Another kremvax

Skip this part if you have no `kremvax` in `~/.cargo/bin`. In Emacs,
type this after `M-:`, then `RET`:

```elisp
(setq kremvax-program "~/.cargo/bin/kremvax")
```

Then `M-x kremvax-version RET`. **You should see** `kremvax.el
0.1.0-alpha4, Kremvax 0.1.0-…, ~/.cargo/bin/kremvax`, with the version
of the one you installed. In People, press `g`. **You should see** the
Kremvax line name `~/.cargo/bin/kremvax` too. If a walkthrough ever
seems to run the wrong Kremvax, this line says which one it is.

## 10. Clean up

Quit Emacs with `C-x C-c`. Stop the relay with Ctrl-C in the first
terminal, then:

```bash
rm -rf /tmp/kremvax-walkthrough
```

Your own home in `~/.local/share/kremvax` was never used.

## Notes from trying it

**2026-12-19, dharmatech, Linux.** Went through every part; everything
showed as written.
