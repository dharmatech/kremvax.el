# Walkthroughs

Step-by-step sessions for trying a part of kremvax.el by hand: what to
type, and what you should see after each step.

**They are a journal, not a manual.** Each walkthrough is dated and
names the commit it was written for. It is corrected while it is first
being tried, if a step turns out wrong, and after that it is left as it
was. Later versions may change keys or what the buffers show; nobody
goes back to update an old walkthrough. When a part needs trying again,
a new walkthrough is written.

What they have in common:

- **Linux,** with bash and Emacs 29.1 or later.
- **Nothing real is touched.** Each uses a relay on your own machine
  (the `local-relay` example from the Kremvax repository) and homes
  under `/tmp`, so your own identity and stores stay as they are, and
  nothing goes to a public relay.
- **Kremvax from its repository,** built in `~/src/kremvax` and put on
  your `PATH` for the session, and kremvax.el loaded from
  `~/src/kremvax.el` into an `emacs -Q`, or installed from it into an
  Emacs with a directory of its own, so your own Emacs setup stays out
  of it.
- **Notes at the end** from the people who tried it: what worked, what
  didn't, and what the walkthrough got wrong.

Files are named `YYYY-MM-DD-topic.md`, so they list in the order they
were written.

| Date | Walkthrough | Written for |
|---|---|---|
| 2026-12-18 | [The groups buffer](2026-12-18-groups.md): phase 1, `M-x kremvax`, making an identity, subscribing, syncing | Phase 1, before the first commit; Kremvax v0.1.0-alpha.8 |
| 2026-12-18 | [A group's threads](2026-12-18-threads.md): phase 2, trust marks, folded threads, the reading mode, looking into a group | Phase 2, on top of `a68ec59`; Kremvax v0.1.0-alpha.8 |
| 2026-12-18 | [Reading a thread](2026-12-18-reading.md): phase 3, new posts, folded strangers and muted posts, moving around, `SPC` through everything | Phase 3, on top of `8a04c74`; Kremvax v0.1.0-alpha.8 |
| 2026-12-18 | [Trust and mute](2026-12-18-trust.md): phase 4, `t`, `x`, `m` and `M` from a thread list and a thread, the namesake warning, redrawing in place | Phase 4, on top of `0cb97d2`; Kremvax v0.1.0-alpha.8 |
| 2026-12-18 | [Writing](2026-12-18-writing.md): phase 5, new threads and replies, the draft buffer, `not sent yet`, deleting your own post | Phase 5, on top of `928aea0`; Kremvax v0.1.0-alpha.8 |
| 2026-12-18 | [Browse](2026-12-18-browse.md): phase 6, the tree of groups, scanning in the background, looking into a group, subscribing, relays that aren't reached | Phase 6, on top of `3ceced1`; Kremvax v0.1.0-alpha.8 |
| 2026-12-18 | [People](2026-12-18-people.md): phase 7, whom you trust and through whom, trusting by key or by name, a name two people use, the trust depth, undoing from each line | Phase 7, on top of `3b46180`; Kremvax v0.1.0-alpha.8 |
| 2026-12-18 | [Installing, and a tour](2026-12-18-tour.md): phase 8, the release; installing as a package into an Emacs of its own, then every screen, from making an identity to People. Start here if you're new | Phase 8, on top of `7e0f568`; kremvax.el 0.1.0-alpha3; Kremvax v0.1.0-alpha.8 |
| 2026-12-19 | [Where your secret key is](2026-12-19-key-location.md): the groups buffer after making an identity, `M-x kremvax-whoami`, and an older Kremvax | On top of `2bc2cdd`, before committing; Kremvax v0.1.0-alpha.9 |
| 2026-12-19 | [You, in People](2026-12-19-you-in-people.md): your name, npub, key, config, relays and versions at the top of People, `W` on your npub, a one-line `M-x kremvax-whoami`, and `M-x kremvax-version` | On top of `0322015`, before committing; Kremvax v0.1.0-alpha.9 |
| 2026-12-24 | [Mentions](2026-12-24-mentions.md): people mentioned in a post by name, their npub with `W`, mentioning people yourself, two people of one name, the public relays, and an older Kremvax | On top of `0504e92`, before committing; Kremvax v0.1.0-alpha.20 |
| 2026-12-24 | [Replies to you](2026-12-24-replies-to-you.md): the line above your groups, the list, reading on through replies with `SPC`, the posts below a mention, a group you don't follow, and what a sync says | On top of `b3ab6d3`, before committing; Kremvax v0.1.0-alpha.20 |
| 2026-12-24 | [Likes](2026-12-24-likes.md): the heart on a post, `l` and `L`, what you can't like, whose likes count, a flood of likes, keeping your place while a sync ends, and a group you don't follow | On top of `d4d357c`, before committing; Kremvax v0.1.0-alpha.20 |
| 2026-12-24 | [Likes of your posts](2026-12-24-likes-of-your-posts.md): the line under Replies to you, the list and its dots, a like that comes while the list is open, one taken back, muting someone who likes your posts, reading on with `SPC`, and a flood | On top of `6956cf7`, before committing; Kremvax v0.1.0-alpha.20 |
| 2026-12-24 | [A sync every few minutes](2026-12-24-timed-sync.md): `kremvax-sync-interval`, news once you pause, an open thread that waits, a prompt, being offline, and turning it off | On top of `00c4402`, before committing; Kremvax v0.1.0-alpha.20 |
| 2026-12-24 | [Relays that missed a post](2026-12-24-missed-relays.md): a relay that is down and one that refuses, what each still lacks, catching up, a post no relay takes, and removing a relay | On top of `108aeea`, before committing; Kremvax v0.1.0-alpha.20 |
| 2026-12-24 | [Folding older quotes](2026-12-24-older-quotes.md): a quote inside a quote, opening and folding it with `RET` or a click, a post with several, and a sync that says how many new posts there are to read | On top of `b46c205`, before committing; Kremvax v0.1.0-alpha.21 |
| 2026-12-24 | [A tree view of a thread](2026-12-24-tree-view.md): `T`, going from post to post, folded and muted posts, the window of the post, a post that arrives while you read, writing a reply, and trust while a thread is out of sight | On top of `7fde1a0`, before committing; Kremvax v0.1.0-alpha.21 |
