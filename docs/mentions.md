# Mentions in Emacs

Date: 2026-12-24. Status: built as decided, with all six decisions taken
as recommended.

The first of eight features that bring kremvax.el from Kremvax
0.1.0-alpha.9 up to 0.1.0-alpha.20. Kremvax got mentions in
0.1.0-alpha.11, and its JSON already has everything needed here.

## Why

- **A mention shows as a raw link.** Kremvax writes one into a post as
  `nostr:npub1…`, 69 characters long. kremvax.el shows it as it is:

  ```text
  Hello nostr:npub1yle5395wum9dqan2vcmnrmag6wxn7y940vjfpcaxm0jm0edg4x9qp8hhqc, what was yours?
  ```

- **You can already mention people from Emacs, but it doesn't say so.**
  In a draft, `@nooga` becomes a link to the nooga you trust, and a
  pasted npub mentions anyone. If you trust nobody called nooga, the
  word stays text and nobody is told. Kremvax reports both; kremvax.el
  drops the report.

## The proposal

In a thread, each mention shows by name, as your own store has it, never
as the author wrote it:

```text
Ask @nooga ✓, not @nooga (not the nooga you trust), who only borrowed the name.
@Mara Lindqvist ✓ knows too, and so does @npub1ra8l5g…erd7. Not @Rex ✗.

> quoted: @nooga ✓

In code a link stays as typed: `nostr:npub1mjdud4cyuntgflhe7udr64lf0khdjer454q9j0gdcs4s8magap3svz3n3d`
```

That is a prototype's real output, on a private relay. The tooltip over a
mention gives the short npub and how you stand with the person:

```text
Mara Lindqvist (npub1zgpu2j…kdjn).  Trusted through others: you → nooga → Mara Lindqvist
```

After you post, the echo area says who was mentioned, and which `@words`
named nobody you trust.

## Decisions

Decided 2026-12-24: all six as recommended.

1. **How a mention looks.**
   - a. As in the GUI: `@name`, then `✓` or `✗`. The path of trust is in
     the tooltip, and a copy of a trusted person's name is spelled out:
     `@nooga (not the nooga you trust)`.
   - b. With the marks authors have: `@Mara Lindqvist ✓ via nooga`, and
     `@nooga !` for a copy.

   Recommendation: a. "✓ via nooga" is hard to read in the middle of a
   sentence, and a lone `!` there looks like punctuation.
   **Decided:** as in the GUI.

2. **What is in the buffer.**
   - a. The name takes the link's place. `C-s nooga` finds it, and
     copying the text copies `@nooga ✓`.
   - b. The link stays, and only looks like the name. Copying the text
     copies the link, but `C-s nooga` doesn't find it.

   Recommendation: a. Reading and searching are what a thread is for.
   `F` and `R` quote the real links either way, since Kremvax writes the
   draft.
   **Decided:** the name takes the link's place.

3. **The keys on a mention.**
   - a. None, as in the GUI: every key acts on the post and its author.
   - b. `W` copies the npub of the person mentioned, when point is on
     the mention. `t`, `x` and `m` still act on the post's author.
   - c. `t`, `x` and `m` act on the person mentioned too.

   Recommendation: b. With the link gone from the screen, `W` is the way
   to get the key, to mention or trust that person. With c, a stray
   point would trust or mute the wrong person.
   **Decided:** `W` only.

4. **What it says after you post.** Today the echo area says `Posted …;
   syncing to send it`, and the sync's own message replaces it. On a
   relay on the same machine that took 0.4 seconds, too short to read a
   warning.
   - a. Say everything before the sync.
   - b. Say whom you mentioned before the sync, and repeat after it only
     what needs your attention: the `@words` that stayed text.

     ```text
     Posted "Trying it" in test.kremvax, mentioning nooga ✓ and Don Knuth; syncing to send it
     Synced: 0 new, 1 sent.  @nobody isn't anyone you trust, so it stayed text: paste their npub to mention them
     ```

   Recommendation: b. When no sync follows a post
   (`kremvax-sync-after-post` is nil), one message says it all.
   **Decided:** before the sync whom you mentioned, after it what stayed
   text.

5. **The oldest Kremvax it works with.**
   - a. 0.1.0-alpha.20, for this feature and the next four.
   - b. Still 0.1.0-alpha.8, with each feature there only when Kremvax
     has it.

   Recommendation: a. Every screen then has one way to look, and the
   special cases for alpha.8 go. Linux users can download alpha.20. The
   cost: someone who updates only kremvax.el must update Kremvax before
   reading on, and the error says so. The check compares versions, since
   alpha.15 to alpha.20 added no names to Kremvax's list of features.
   **Decided:** 0.1.0-alpha.20.

6. **The release.**
   - a. Release this as 0.1.0-alpha6 once you've tried it.
   - b. Commit and push, and release after a few more features.

   Recommendation: a. It fixes something that looks broken today.
   **Decided:** 0.1.0-alpha6, once tried.

## Left for later

- **Hearing that someone mentioned you** comes with Replies to you, the
  next feature.
- **Names in a draft.** A quoted mention stays a raw link while you
  write, as the GUI's did at first. That comes with completing names
  after `@`.
- **Choosing between two people of one name.** `@nooga`, when you trust
  two of them, already leaves the draft open and says why. Kremvax's
  message gives only short npubs; `T`, then `W` on the right line,
  copies the whole one. Completing names will let you pick.

## Work

- kremvax.el only.
- The names go in before the text is cleaned. Kremvax counts a mention's
  place in the text as written, so taking out a control character first
  would shift every mention after it.
- Marks keep their colors inside a quote, where today the whole line
  gets the quote's face.
- `C` names the post it is about to delete by its first words. Those get
  names for links too.
- JSON recorded from alpha.20, and tests for each kind of mention, an
  emoji and a control character before one, `W`, and both messages.
- The help of the compose buffer and the README say how to mention
  someone. A dated walkthrough.

Two small fixes went in a commit of their own:

- A new identity is told the right public relays: relay.primal.net and
  relay.ditto.pub, not nos.lol.
- One test, `kremvax-test-people-keys`, passed only when another had run
  before it.
