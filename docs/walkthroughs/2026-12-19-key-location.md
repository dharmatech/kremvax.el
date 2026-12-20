# Walkthrough: where your secret key is

> A journal entry, not kept up to date (see [README](README.md)).
> Written 2026-12-19 for kremvax.el on top of `2bc2cdd` (0.1.0-alpha3),
> before the change was committed, with Kremvax v0.1.0-alpha.9. Linux.

On 2026-12-19, ggxx-sdf on Reddit, who posts on Kremvax as ggxx, asked
where on their system the private key for their npub is
([#1](https://github.com/dharmatech/kremvax.el/issues/1)). Nothing in
kremvax.el said. Kremvax 0.1.0-alpha.9 now gives the path in its JSON
([kremvax#4](https://github.com/dharmatech/kremvax/issues/4)), and
kremvax.el uses it: right after it makes your identity, the groups
buffer says where the key is, and `M-x kremvax-whoami` says so at any
time. With an older Kremvax, both still work and leave the path out.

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

**You should see** `kremvax 0.1.0-alpha.9`, from the build, even if an
older `kremvax` is installed in `~/.cargo/bin`. If it says
`0.1.0-alpha.8`, Emacs would use that one too, and parts 3 and 4 would
show nothing about your key: check the `export PATH` line.

## 2. Start Emacs with kremvax.el

From the second terminal, so that Emacs gets its `PATH` and
`KREMVAX_HOME`:

```bash
emacs -Q -L ~/src/kremvax.el -l kremvax &
```

**You should see** a plain Emacs with `*scratch*`.

## 3. A new identity

`M-x kremvax RET`. **You should see** `Kremvax has no identity in
/tmp/kremvax-walkthrough/alice yet ([N]ew, [K]ey I have, [Q]uit, [?])`.
Then:

1. Press `n`. At `Your name, as others will see it:` type `alice RET`.
2. At the question about relays, press `o`, for another.
3. At `Relay (such as ws://127.0.0.1:7777):` type
   `ws://127.0.0.1:7780 RET`.

**You should see** the `*kremvax*` buffer, with `Synced: 0 new, 1 sent`
in the echo area, and:

```text
You follow no groups yet.  U subscribes to one, such as nostr.apps.kremvax.

Your secret key is in /tmp/kremvax-walkthrough/alice/data/secret.key.
Keep a backup: whoever has it can post as you.
```

The last two lines are new. In your usual home, the path would be
`~/.local/share/kremvax/secret.key`.

Press `g` to sync again. **You should see** `Synced: 0 new`, and the
two lines still there.

## 4. Asking later

`M-x kremvax-whoami RET`. **You should see** in the echo area, with a
pause of two seconds in the middle, while Emacs shows that `M-x kr-wh`
is a shorter way to type the command:

```text
You are alice, npub1….  Your secret key is in /tmp/kremvax-walkthrough/alice/data/secret.key: keep a backup, and never share it
```

with your whole npub. In the terminal, compare:

```bash
kremvax whoami
```

**You should see** the same npub and the same key file, with your
config and relay.

## 5. Only right after making it

In `*kremvax*`, press `U` and type `test.kremvax RET`. **You should
see** `test.kremvax  0 threads`, and the two lines about your key gone.

`M-x kremvax RET` again, then press `u` on `test.kremvax` and answer
`y`. **You should see** `Unsubscribed from test.kremvax` and `You
follow no groups yet.` without the two lines: they come only in the
run of `M-x kremvax` that made your identity. `M-x kremvax-whoami`
still says where the key is.

## 6. A home with no identity

In Emacs, type this after `M-:`, then `RET`:

```elisp
(setq kremvax-home "/tmp/kremvax-walkthrough/nobody")
```

Then `M-x kremvax-whoami RET`. **You should see** `Kremvax has no
identity here yet: M-x kremvax offers to make one`. Put it back:

```elisp
(setq kremvax-home nil)
```

## 7. With Kremvax 0.1.0-alpha.8

Skip this part unless an older Kremvax is still installed. In the
terminal:

```bash
~/.cargo/bin/kremvax --version
```

If it says `kremvax 0.1.0-alpha.8`, point Emacs at it with `M-:`:

```elisp
(setq kremvax-program "~/.cargo/bin/kremvax")
```

Then `M-x kremvax-whoami RET`. **You should see** `You are alice,
npub1….  Kremvax 0.1.0-alpha.9 or later also says where your secret
key is`.

Make one more identity with it, in a home of its own:

```elisp
(setq kremvax-home "/tmp/kremvax-walkthrough/bob")
```

`M-x kremvax RET`, then `n`, `bob RET`, `o` and `ws://127.0.0.1:7780
RET`. **You should see** `You follow no groups yet.` with nothing about
a secret key: Kremvax 0.1.0-alpha.8 doesn't say where it put it.

## 8. Clean up

Quit Emacs with `C-x C-c`. Stop the relay with Ctrl-C in the first
terminal, then:

```bash
rm -rf /tmp/kremvax-walkthrough
```

Your own home in `~/.local/share/kremvax` was never used.

## Notes from trying it

**2026-12-19, dharmatech, Linux.** Went through every part. On the
first try the `export PATH` line ran in the home folder, so Emacs used
Kremvax 0.1.0-alpha.8 from `~/.cargo/bin` and the groups buffer said
nothing about the key; part 1 now goes to `~/src/kremvax` first and
uses `$HOME`. From there, everything showed as written.
