# Replies to you in Emacs

Date: 2026-12-24. Status: built as decided, with all seven decisions
taken as recommended.

The second of eight features that bring kremvax.el up to Kremvax
0.1.0-alpha.20, after [mentions](mentions.md). Kremvax got replies to you
in 0.1.0-alpha.10 and mentions of you in alpha.11, and its JSON already
has everything needed here.

## Why

- **Someone answers you, and Emacs doesn't say so.** Every sync fetches
  the replies to your posts, the posts in threads you started, and the
  mentions of you, in any group. kremvax.el says only `Synced: 5 new`.
- **If you don't follow the group, you can't find them.** The groups
  buffer says `You follow no groups yet`, while the answers are already
  stored on your machine.
- **A group you only look into looks up to date, and isn't.** A sync asks
  only about the groups you follow. The GUI and the CLI say so;
  kremvax.el doesn't.

## The proposal

Above your groups is a line for the replies to you, with the number you
haven't read:

```text
      5  Replies to you    3 threads  9 posts hidden

      3  test.kremvax       1 thread  868 posts hidden
```

It opens a list, the newest first:

```text
   From                          Subject                               Group                   Age
 ● nooga ✓                       Terminals I still miss (was: Who re…  test.kremvax            2m
 ● nooga ✓                       Tabs or spaces, 1978 edition          comp.editors            2m    mentions you
 ● Rex                           Who remembers their first terminal?   test.kremvax            3m
 ● nooga ✓                       Who remembers their first terminal?   test.kremvax            3m
 ● Mara Lindqvist ✓ via nooga    Who remembers their first terminal?   test.kremvax            3m
   nooga ✓                       Macros or functions?                  comp.lang.lisp          3m
 ● Don Knuth                     A question about VT220s               alt.folklore.computers  3m    mentions you
```

Both are a prototype's real output, on a private relay, from two
different homes. In the second, you follow no groups at all.

`RET` opens the reply in its thread. The other keys are those of a thread
list: `n` and `p` to the next and previous unread, `t`, `x` and `m` for
the person on the line, `M` for the thread, `/`, `g`. `q` in the thread
goes back to this list, and `q` in the list goes back to where you opened
it, as in People.

What your mutes and the reading mode leave out is only counted, as
Kremvax does. A reply in a group you follow counts in both places, and
reading it in either clears both.

With no groups followed, the buffer says:

```text
      6  Replies to you    4 threads

You follow no groups yet.  U subscribes to one, such as nostr.apps.kremvax,
and B browses the groups on your relays.  Replies to you arrive either way.
```

## Decisions

Decided 2026-12-24: all seven as recommended.

1. **Where it shows.**
   - a. A line above the groups, which opens a list of its own. In Gnus
     terms it is one more group, at the top: `n` stops there when
     something is unread, and `RET` or `SPC` opens it. It is always
     there, even with nothing in it.
   - b. Only the list, with its key, and the count in the header line.
   - c. The unread replies themselves, above the groups.

   Recommendation: a. You see the count where you already look, and there
   is nothing new to learn. With c, a busy day pushes your groups off the
   screen.
   **Decided:** a line above the groups.

2. **The key that opens it from anywhere in the groups buffer,** besides
   `M-x kremvax-replies`.
   - a. `R`. Capitals already open the other screens here: `B` Browse and
     `T` People. That leaves `L` for the likes of your posts.
   - b. `@`, which opens your mentions in mastodon.el. It is hard to type
     on some keyboards.
   - c. `i`, for inbox.

   Recommendation: a. Gnus has no such list to take a key from; its `R`
   there restarts Gnus. In a thread, `R` still replies with a quote. The
   groups buffer has no post to reply to.
   **Decided:** `R`.

3. **Replies or threads.**
   - a. One line for each reply, as above and in `kremvax replies`. You
     see who answered, and `t`, `x` and `m` act on that person.
   - b. One line for each thread, as in the GUI: its subject, who started
     it, how many replies.

   Recommendation: a. Who answered is the news, and in b the line usually
   shows your own name, since you started the thread. The cost: a busy
   thread takes many lines, and opening one of them marks them all read,
   since Kremvax marks the whole thread.
   **Decided:** one line for each reply.

4. **Where point lands in the thread.**
   - a. On the reply you chose.
   - b. On the first new post, as from a thread list.

   Recommendation: a. The new posts above it still say `new`, and `p`
   goes back to them.
   **Decided:** on the reply you chose.

5. **What `SPC` does at the end of that thread.**
   - a. Opens the next unread reply down the list, then goes on to your
     groups, as it does from one group to the next. Coming from your
     groups, it reaches the replies after the last group.
   - b. What it does now: opens the next unread thread in that thread's
     group, even a group you don't follow.

   Recommendation: a. `SPC` then reads everything new, replies first.
   **Decided:** the next unread reply, then your groups.

6. **What the sync message says.**
   - a. How many, in the GUI's words:

     ```text
     Synced: 5 new, 1 sent.  4 new replies to you
     Synced: 3 new.  1 new mention of you
     Synced: 0 new.  You follow no groups, so only replies to you were fetched
     ```

   - b. Who and where, when there is only one: `nooga ✓ replied to you in
     "Macros or functions?"`.

   Recommendation: a. With b, any stranger could put a name and a subject
   of their choosing in your echo area, whatever buffer you are in.
   **Decided:** how many.

7. **A group you don't follow.**
   - a. A line above its threads, and a new key there, `S`, which scans
     only this group. Browse has the same scan as `C-u S`.

     ```text
     You don't follow comp.editors, so a sync doesn't bring its new posts.
     S looks for them now, u subscribes.  Replies to you arrive either way.
     ```

     A thread there says it too, below the last post, with the same `S`:
     `You don't follow comp.editors, so later posts may be missing: S
     looks for them`.
   - b. The line above the threads, and nothing in the thread.
   - c. Only the header line, which now says `not subscribed: u
     subscribes`.

   Recommendation: a. The thread needs it as well: a mention brings the
   posts above it, and nothing below. In my test someone mentioned you in
   a thread, and two answers followed. Emacs would show 3 of the 5 posts,
   until a scan brought the rest. As for c, that header is already about
   90 columns wide and gets cut off.
   **Decided:** above the threads and in the thread, with `S`.

## Left for later

- **Likes of your posts** get a line under this one, two features on.
- **Hearing about a reply while Emacs sits idle.** kremvax.el syncs when
  it starts, after you post, and on `g`. The first design also promised
  `kremvax-sync-interval`, for a sync every few minutes, and it was never
  built. It matters more now, and is small enough to come next, if you
  want it.

## Work

- kremvax.el only.
- Drawing the groups buffer runs a second command, `kremvax replies`. It
  took 0.05 s with 900 posts stored, and `groups` 0.07 s.
- Tests from JSON recorded with alpha.20: replies, a mention that starts a
  thread, one deep in a thread, a changed subject, each reading mode, a
  mute, no groups followed, and `SPC` and `q` along the whole way.
- The README, the help of each buffer and `docs/design/design.md`. A dated
  walkthrough.
- Released as 0.1.0-alpha7, once tried.

Settled while building:

- `M-x kremvax` puts point on the first line with something unread, or
  else on the first group. It used to be the first group always, which is
  no longer the first line.
- `m` and `M` take a reply out of the list, since `replies` only counts
  what you muted. People undoes them.
- The header line of a group you don't follow now says only `not
  subscribed`; the lines above its threads have the keys.
- Fixed on the way: after `SPC` had read on through a group, `q` put point
  on the thread opened first, and not on the one just read.
