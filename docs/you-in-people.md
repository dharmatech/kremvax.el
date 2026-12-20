# You, in People: your identity and versions in Emacs

Date: 2026-12-19. Status: built as decided, with all eight decisions
taken as recommended, in kremvax.el 0.1.0-alpha5.

## Why

- **`M-x kremvax-whoami` is awkward.** Since 0.1.0-alpha4 it puts your
  name, your full npub and your key file in the echo area. In a usual
  frame that wraps over three lines and breaks the npub. It disappears
  at the next key or click. Copying the npub from it means going to
  `*Messages*`. The echo area is for short feedback that fits on one
  line.
- **You can't see from Emacs which Kremvax it runs.** kremvax.el checks
  `kremvax --json version` once per session and keeps nothing. On
  2026-12-19 that hid a walkthrough's `PATH` mistake: Emacs was running
  Kremvax 0.1.0-alpha.8 from `~/.cargo/bin`, and nothing on screen said
  so.
- **The GUI keeps all of this on one page.** Its Settings page has, in
  order: your name, relays, sync, the trust lists, the trust depth, the
  reading mode, muted people, and "Your identity" (public key with a
  Copy button, secret key file, config file, a reminder to keep a
  backup). kremvax.el's People buffer (`T`) is already the trust and
  mute part of that page.

## What Emacs does for this

- **The echo area:** feedback that fits on one line, such as `Synced: 0
  new` or `M-x emacs-version`.
- **A read-only buffer with `q` and `g`:** for information you read,
  copy and come back to. Examples are `describe-package`, `C-h v`,
  Magit's status buffer, and mu4e's main view, which lists its database
  path and maildir. Every kremvax.el screen is already like this.
- **Transient**, the Magit-style menus built into Emacs since 28: for
  changing settings while their current values are shown. kremvax.el's
  keys already change what it has (`/` for the reading mode, `+` and `-`
  for the trust depth).
- **Customize:** Emacs-side options saved in your init file. kremvax.el's
  are there already (`M-x customize-group RET kremvax`). Your identity,
  relays and trust live in Kremvax's own files, which the GUI and the
  command line share, so they don't belong in Customize.

## The proposal

A "You" section at the top of People:

```text
 People · trust depth 2: + and - change it · synced 16:20

You
   Name         carol
   Public key   npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6
   Secret key   ~/.local/share/kremvax/secret.key: keep a backup, and never share it
   Config       ~/.config/kremvax/config.toml
   Relays       wss://nos.lol, wss://relay.primal.net
   Kremvax      0.1.0-alpha.9, ~/.cargo/bin/kremvax
   kremvax.el   0.1.0-alpha4

People you trust (✓), on your public trust list
   …
```

`M-x kremvax-whoami` then fits on one line, and a new
`M-x kremvax-version` says which versions are running, the way
`emacs-version`, `gnus-version` and `magit-version` do.

## Decisions

Decided 2026-12-19: all eight as recommended.

1. **Where the section goes.**
   - a. At the top of People (`T`).
   - b. In a buffer of its own, `*kremvax settings*`, with a key in the
     groups buffer.
   - c. In a `*Help*` buffer that `kremvax-whoami` opens.

   Recommendation: a. The GUI's one Settings page stays one screen in
   Emacs, and People already has `q`, `g`, `?` and `W`, and redraws
   after each change. When People opens, point still starts on the
   first person, so `t`, `x`, `m` and `M` work as they do today.
   **Decided:** at the top of People.

2. **What it shows.** Your name, your full npub, the secret key file,
   the config file, your relays, the Kremvax version with the path of
   the `kremvax` program kremvax.el runs, and kremvax.el's own version.

   Recommendation: all seven. The home has no line of its own: the
   paths show it. With Kremvax 0.1.0-alpha.8, the secret key and config
   lines say that Kremvax 0.1.0-alpha.9 or later says where they are.
   **Decided:** all seven.

3. **Copying your npub.** `W` on the Public key line copies it, as `W`
   already copies the npub of the person on the line.

   Recommendation: yes.
   **Decided:** yes.

4. **The secret key file.**
   - a. Plain text.
   - b. A link that opens its folder in Dired.

   Recommendation: a. Nothing in Emacs should be one key away from
   visiting the key in a buffer.
   **Decided:** plain text.

5. **Changing your name and relays.**
   - a. Shown only. The command line changes them (`kremvax profile
     set`, `kremvax relay add` and `remove`), as section 6 of the
     design decided for the first version.
   - b. Keys to change them from People, as the GUI's Settings page
     does.

   Recommendation: a for now. b can come with a later pass toward GUI
   parity.
   **Decided:** shown only.

6. **`M-x kremvax-whoami`.**
   - a. One line, with the short npub: `You are carol
     (npub1qkpw27…kev6); secret key in ~/.local/share/kremvax/secret.key`.
   - b. It opens People at the You section instead.
   - c. It goes away, and People is the only place.

   Recommendation: a. It stays a quick answer that fits on one line,
   and People has the rest.
   **Decided:** one line, with the short npub.

7. **`M-x kremvax-version`.** One line in the echo area: `kremvax.el
   0.1.0-alpha4, Kremvax 0.1.0-alpha.9 (~/.cargo/bin/kremvax)`.

   Recommendation: yes. It's the convention for Emacs packages, and it
   answers "which Kremvax is this Emacs running?" without opening
   anything.
   **Decided:** yes.

8. **Where the versions come from.**
   - kremvax.el: `package-get-version`, which reads the `Version:` line
     when kremvax.el is compiled or loaded, so it can't fall out of
     step. Checked on Emacs 30.2 from a compiled file; it is in Emacs
     27 and later.
   - Kremvax: the `kremvax --json version` that kremvax.el already runs
     once per session, now kept.
   - The program: `executable-find` on `kremvax-program`, the same
     lookup kremvax.el uses to run it.

   Recommendation: these three.
   **Decided:** these three.

## Work, once decided

- kremvax.el only. Kremvax 0.1.0-alpha.9 already has everything needed
  in its JSON: `profile`, `whoami`, `relays` and `version`.
- Drawing People also runs `profile`, `whoami` and `relays`. Each is a
  local read, like `trusted` and `muted`.
- Recorded JSON for `relays`, and tests for the section, for alpha.8's
  `whoami`, `W` on your own line, `kremvax-whoami` and
  `kremvax-version`.
- The README's People bullet and its "Your secret key" section point
  to the new lines. The design's People screen shows them.
- A dated walkthrough. Release as 0.1.0-alpha5, one commit with the
  `Version:` line, tagged.
