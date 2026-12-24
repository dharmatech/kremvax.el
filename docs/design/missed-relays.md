# Relays that missed a post, in Emacs

Date: 2026-12-24. Status: built as decided, with all six decisions
taken as recommended.

The fifth of eight features that bring kremvax.el up to Kremvax
0.1.0-alpha.20, after [likes of your posts](likes-of-your-posts.md) and
[a sync every few minutes](timed-sync.md). Kremvax got this in
0.1.0-alpha.19, and its JSON already has everything needed here.

## Why

- **A relay can refuse your post, and Emacs says nothing.** A post counts
  as sent once one relay accepts it. With one relay that accepts and one
  that refuses, Emacs says `Synced: nothing new, 1 sent`, and `M-x
  kremvax-sync-details` lists the second relay as if all were well. People
  who read only that relay never see your post.
- **A relay that was down catches up, and Emacs doesn't say that either.**
  You see `1 relay not reached`, and never learn whether your post got
  there in the end.

## The proposal

The sync message says when a relay doesn't take what you just sent, and
when one catches up:

```text
Synced: nothing new, 1 sent, 1 relay didn't take it (M-x kremvax-sync-details)
Synced: nothing new, 1 relay caught up
```

`M-x kremvax-sync-details` says what each relay still lacks, and why. Here
7732 is down, and 7733 refuses every post:

```text
ws://127.0.0.1:7731: 0 new, 3 already here
ws://127.0.0.1:7732: not reached
  could not connect: Connection refused (os error 111)
  still lacks 1 of your posts or updates, which it gets once it is reached
ws://127.0.0.1:7733: 0 new, 0 already here
  still lacks 7 of your posts or updates
  last problem: blocked: this relay takes posts from its members only

A relay that didn't take something is asked again after a day, for a week.
If it never does, `kremvax relay remove URL' in a terminal removes it.
```

Once 7732 is back, the next sync brings it what it missed:

```text
ws://127.0.0.1:7732: 0 new, 2 already here
  took 1 of your posts or updates that it had missed
```

All of these are a prototype's real output, on private relays.

What to do about each:

| | What Kremvax does | What you can do |
|---|---|---|
| Down | Sends everything at the first sync that reaches it | Nothing |
| Refuses, or doesn't answer in time | Asks again after a day, for a week. New posts are offered at once | Read why. Keep the relay if you like to read there, or remove it in a terminal |

Kremvax gives one reason for each relay. It can be a refusal in the
relay's own words, or just `timeout`, so Emacs says `didn't take it`, and
not `refused it`.

The same screen also names what no relay has yet, such as `Thread in
test.kremvax: "Notes on the engine"`. Today it gives an ID, and nothing at
all when you are offline.

## Decisions

Decided 2026-12-24: all six as recommended.

1. **Where it shows.**
   - a. In `M-x kremvax-sync-details`, with the sync message pointing
     there. The GUI has it in the same place, under Details.
   - b. Also as a line in the groups buffer, for as long as a relay lacks
     something.
   - c. Also beside each relay in People.

   Recommendation: a. With b, a relay that refuses your posts would keep
   that line there for a week after each one, and often there is nothing
   to do about it.
   **Decided:** only in the sync details.

2. **What the message says when a relay doesn't take what you just sent.**
   - a. How many relays, once, in the sync that sent it, as above. Later
     syncs don't repeat it.
   - b. Which relay, and its reason. That can be long, and the message may
     also have replies and likes to tell you about.
   - c. Nothing, as now, and as in the GUI.

   Recommendation: a. With c, you would have to look at the details after
   each post to find out.
   **Decided:** how many relays, once.

3. **What the message says when a relay has caught up.**
   - a. `1 relay caught up`, once.
   - b. Nothing. The details say it, until the next sync.

   Recommendation: a. It answers the earlier `1 relay not reached`, and
   it's four words.
   **Decided:** `1 relay caught up`, once.

4. **Whether a sync from `kremvax-sync-interval` speaks of any of this.**
   - a. No. Only the details have it. You decided that those syncs speak
     only of news for you.
   - b. Only when a relay doesn't take something.

   Recommendation: a. Posting starts a sync of its own, and that one tells
   you. The cost: a relay often catches up during a timed sync, and then
   you don't hear of it.
   **Decided:** no.

5. **When Kremvax gives up, after a week.**
   - a. Say nothing. The relay's `still lacks` line goes away.
   - b. Say so in the details of that sync.

   Recommendation: a. There is no command to send a post again, so there
   would be nothing to do. For b, Emacs would also have to guess: Kremvax
   doesn't say whether it gave up or you deleted the post.
   **Decided:** nothing is said.

6. **Whether the post itself shows it,** beside its date, where `not sent
   yet` is.
   - a. No.
   - b. Yes, such as `not on 1 relay`. Kremvax's JSON gives only a number
     for each relay, not which posts, so it would need an addition first.

   Recommendation: a. A relay that is down for an hour is normal, and one
   that refuses would mark everything you write for a week.
   **Decided:** no.

## Work

- kremvax.el only. One more command, `kremvax outbox`, at the end of each
  sync; it took 0.01 s. Drawing the groups buffer stays as it is.
- Tests from JSON recorded with alpha.20: a relay down, refusing, silent,
  refusing and then down, catching up with and without something new to
  send, several relays at once, everything refused, offline, and a timed
  sync.
- The README, the help and `docs/design/design.md`. A dated walkthrough,
  with a small script for a relay that refuses every post, since Kremvax's
  own test relay takes everything.
- Released as 0.1.0-alpha11, once tried.

Settled while building:

- `g` in the details syncs, as in every Kremvax buffer. It was an error.
- What no relay has yet now comes from `kremvax outbox` too, so it is
  listed after a sync that failed because you are offline.
- The message is worked out from how many items each relay accepted, since
  `sync` doesn't name a refusal. If a relay takes something it had missed
  and refuses your new post in the same sync, the message doesn't say so,
  but the details do.
- If `kremvax outbox` fails, the details leave out what each relay lacks,
  and no relay is said to have caught up.
- The relay that refuses every post is `test/refusing-relay.py`. It needs
  only Python 3.
