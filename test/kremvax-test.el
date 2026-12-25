;;; kremvax-test.el --- Tests for kremvax.el  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Eduardo Cavazos

;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; Run with `make test'.  The tests run a stand-in for the `kremvax'
;; program, test/kremvax-stand-in, which prints JSON recorded from
;; Kremvax 0.1.0-alpha.8 to 0.1.0-alpha.21 (in test/json) or written in
;; the test.  They need neither Kremvax nor a relay.  `new_posts' was
;; added by hand to the syncs from before alpha.21.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'kremvax)

(defconst kremvax-test--directory
  (file-name-directory (or load-file-name buffer-file-name))
  "The directory of the tests.")

(defvar kremvax-test--dir nil
  "The stand-in's directory for the test running.")

(defun kremvax-test--json (name)
  "The JSON recorded in test/json/NAME.json."
  (with-temp-buffer
    (insert-file-contents
     (expand-file-name (concat "json/" name ".json") kremvax-test--directory))
    (buffer-string)))

(defun kremvax-test--reply (name json &optional status stderr sleep)
  "Have the stand-in answer the command NAME with JSON.
STATUS is the exit status, STDERR what to print on standard error,
and SLEEP how many seconds to wait first."
  (let ((base (expand-file-name (concat "replies/" name) kremvax-test--dir)))
    (write-region json nil (concat base ".json") nil 'silent)
    (when status
      (write-region (number-to-string status) nil (concat base ".status") nil 'silent))
    (when stderr
      (write-region stderr nil (concat base ".stderr") nil 'silent))
    (when sleep
      (write-region (number-to-string sleep) nil (concat base ".sleep") nil 'silent))))

(defun kremvax-test--calls (&optional all)
  "Return the arguments the stand-in got, as a string for each call.
Unless ALL, leave out those that only fill in a drawing: `replies' and
`likes --peek', for the lines above the groups, `groups' right after
`show', for whether you follow a thread's group when there is no
groups buffer, and `outbox', for the details of a sync."
  (let* ((file (expand-file-name "calls" kremvax-test--dir))
         (calls (and (file-exists-p file)
                     (with-temp-buffer
                       (insert-file-contents file)
                       (split-string (buffer-string) "\n" t))))
         (before nil))
    (if all
        calls
      (seq-filter (lambda (call)
                    (prog1 (not (or (member call '("--json replies" "--json likes --peek"
                                                      "--json outbox"))
                                    (and (equal call "--json groups")
                                         (not (get-buffer "*kremvax*"))
                                         (string-prefix-p "--json show " before))))
                      (setq before call)))
                  calls))))

(defconst kremvax-test--no-replies
  "{\"mode\":\"collapse\",\"replies\":[],\"muted_replies\":0,\"hidden_replies\":0}"
  "What `kremvax replies' prints when nobody has replied to you.")

(defconst kremvax-test--no-likes
  "{\"mode\":\"collapse\",\"posts\":[],\"muted_likes\":0,\"hidden_likes\":0}"
  "What `kremvax likes' prints when nobody likes a post of yours.")

(defconst kremvax-test--empty-outbox "{\"items\":[],\"missed\":[]}"
  "What `kremvax outbox' prints when every relay has all you wrote.")

(defmacro kremvax-test--with-stand-in (&rest body)
  "Run BODY with `kremvax-program' set to the stand-in.
Unless BODY says otherwise, you follow the groups in groups.json,
nobody has replied to you or likes a post of yours, and every relay
has all you wrote."
  (declare (indent 0) (debug t))
  `(let* ((kremvax-test--dir (make-temp-file "kremvax-test" t))
          (kremvax-program (expand-file-name "kremvax-stand-in" kremvax-test--directory))
          (kremvax-home nil)
          (kremvax-sync-on-start nil)
          (kremvax--checked-program nil)
          (kremvax--version nil)
          (kremvax--profile nil)
          (kremvax--new-npub nil)
          (kremvax--new-key-file nil)
          (kremvax--sync-process nil)
          (kremvax--sync-again nil)
          (kremvax--sync-status nil)
          (kremvax--sync-notes nil)
          (kremvax-sync-interval nil)
          (kremvax-thread-view 'posts)
          (kremvax--sync-quiet nil)
          (kremvax--sync-timer nil)
          (kremvax--pause-timer nil)
          (kremvax--quiet-reports nil)
          (kremvax--scan-process nil)
          (kremvax--scans-waiting nil)
          (kremvax--scan-status nil)
          (kremvax--scanned-homes nil)
          (text-quoting-style 'grave)
          (process-environment
           (append (list (concat "KREMVAX_STAND_IN=" kremvax-test--dir) "KREMVAX_HOME")
                   process-environment)))
     (make-directory (expand-file-name "replies" kremvax-test--dir))
     (kremvax-test--reply "groups" (kremvax-test--json "groups"))
     (kremvax-test--reply "replies" kremvax-test--no-replies)
     (kremvax-test--reply "likes" kremvax-test--no-likes)
     (kremvax-test--reply "outbox" kremvax-test--empty-outbox)
     (unwind-protect
         (progn ,@body)
       (dolist (process (list kremvax--sync-process kremvax--scan-process))
         (when (process-live-p process)
           (delete-process process)))
       (dolist (timer (list kremvax--sync-timer kremvax--pause-timer))
         (when timer
           (cancel-timer timer)))
       (dolist (name (cons "*kremvax sync*" (seq-filter (lambda (name) (string-prefix-p "*kremvax" name)) (mapcar #'buffer-name (buffer-list)))))
         (when (get-buffer name)
           (kill-buffer name)))
       (delete-other-windows)
       (delete-directory kremvax-test--dir t))))

(defun kremvax-test--start ()
  "Have the stand-in answer the startup commands, with two groups."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "profile" (kremvax-test--json "profile"))
  (kremvax-test--reply "groups" (kremvax-test--json "groups")))

(defun kremvax-test--wait-for-sync ()
  "Wait for the syncs and scans running, and their sentinels, to end.
Those waiting for them to end run too."
  (let ((deadline (+ (float-time) 10)))
    (while (and (or (kremvax--busy-p)
                    kremvax--sync-again
                    kremvax--scans-waiting
                    (seq-find (lambda (process)
                                (and process (buffer-live-p (process-buffer process))))
                              (list kremvax--sync-process kremvax--scan-process)))
                (< (float-time) deadline))
      (accept-process-output nil 0.05))))

(defmacro kremvax-test--messages (&rest body)
  "Run BODY, and return the messages it showed, oldest first."
  (declare (indent 0) (debug t))
  `(let ((messages nil))
     (cl-letf (((symbol-function 'message)
                (lambda (format &rest args)
                  (when format
                    (push (apply #'format-message format args) messages)))))
       ,@body)
     (nreverse messages)))

;;;; Text

(ert-deftest kremvax-test-clean ()
  (should (equal (kremvax--clean (string ?a ?\e ?\[ ?3 ?1 ?m ?b #x202e ?c #x2066
                                         ?d ?\r ?e #x85 ?f #x200f ?g))
                 "a[31mbcdefg"))
  (should (equal (kremvax--clean "tab\there\nline") "tab\there\nline"))
  (should (equal (kremvax--clean "✓ ✗ λ 日本") "✓ ✗ λ 日本"))
  (should (equal (kremvax--clean-line "two\nlines\tand a tab") "two lines and a tab"))
  (should-not (kremvax--clean nil)))

(ert-deftest kremvax-test-short-npub ()
  (should (equal (kremvax--short-npub
                  "npub1nk86r54a08yux6d2m2ttlq8yyzgjna3tahv6vtdq74rnqukhk4kqjgeryq")
                 "npub1nk86r5…eryq")))

;;;; Running kremvax

(ert-deftest kremvax-test-run ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "groups" (kremvax-test--json "groups"))
    (let ((groups (kremvax--run "groups")))
      (should (equal (alist-get 'mode groups) "collapse"))
      (should (equal (alist-get 'group (aref (alist-get 'groups groups) 0))
                     "comp.lang.lisp")))
    (should (equal (kremvax-test--calls) '("--json groups")))))

(ert-deftest kremvax-test-run-home ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "groups" (kremvax-test--json "groups"))
    (let ((kremvax-home "/tmp/kremvax-test/alice"))
      (kremvax--run "groups"))
    (should (equal (kremvax-test--calls)
                   '("--json --home /tmp/kremvax-test/alice groups")))))

(ert-deftest kremvax-test-run-error ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply
     "show"
     "{\"error\":{\"kind\":\"not_found\",\"message\":\"no post deadbeef in the local store\",\"id\":\"deadbeef\"}}"
     1)
    (let ((err (should-error (kremvax--run "show" "deadbeef") :type 'kremvax-error)))
      (should (equal (kremvax--error-kind err) "not_found"))
      (should (equal (alist-get 'id (kremvax--error-data err)) "deadbeef"))
      (should (equal (kremvax--describe-error err)
                     "kremvax: no post deadbeef in the local store")))))

(ert-deftest kremvax-test-run-not-json ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "groups" "" 101 "thread 'main' panicked at src/main.rs\n")
    (let ((err (should-error (kremvax--run "groups") :type 'error)))
      (should-not (eq (car err) 'kremvax-error))
      (should (string-match-p "exit status 101" (cadr err)))
      (should (string-match-p "panicked" (cadr err))))))

(ert-deftest kremvax-test-usage-error ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply
     "threads" "{\"error\":{\"kind\":\"usage\",\"message\":\"missing group name\"}}" 2)
    (let ((err (should-error (kremvax--run "threads") :type 'kremvax-error)))
      (should (string-match-p "a bug in kremvax.el; please report it: missing group name"
                              (kremvax--describe-error err))))))

;;;; Starting

(ert-deftest kremvax-test-program-missing ()
  (let ((kremvax-program "kremvax-that-is-not-there")
        (kremvax--checked-program nil)
        (text-quoting-style 'grave))
    (let ((err (should-error (kremvax--check-version) :type 'user-error)))
      (should (string-match-p "Can't find the `kremvax-that-is-not-there' program"
                              (cadr err))))))

(ert-deftest kremvax-test-version-too-old ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" "" 2 "error: unexpected argument '--json' found\n")
    (let ((err (should-error (kremvax--check-version) :type 'user-error)))
      (should (string-match-p "Kremvax 0\\.1\\.0-alpha\\.21 or later is needed" (cadr err)))
      (should (string-match-p "unexpected argument '--json' found" (cadr err))))
    (should-not kremvax--checked-program)))

(ert-deftest kremvax-test-version-old ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" "{\"version\":\"0.1.0-alpha.9\",\"features\":[\"json\",\"paths\"]}")
    (let ((err (should-error (kremvax--check-version) :type 'user-error)))
      (should (equal (cadr err)
                     (format "Kremvax 0.1.0-alpha.21 or later is needed, and %s is 0.1.0-alpha.9: update Kremvax, then try again"
                             (abbreviate-file-name kremvax-program)))))
    (should-not kremvax--checked-program)
    ;; Once it is updated, there is nothing to reset.
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax--check-version)
    (should kremvax--checked-program)))

(ert-deftest kremvax-test-version-later ()
  (dolist (version '("0.1.0-alpha.21" "0.1.0-alpha.22" "0.1.0-alpha.100" "0.1.0-beta.1"
                     "0.1.0" "0.2.0-alpha.1" "1.0.0" "named some other way"))
    (kremvax-test--with-stand-in
      (kremvax-test--reply "version" (format "{\"version\":\"%s\",\"features\":[\"json\"]}" version))
      (kremvax--check-version)
      (should kremvax--checked-program)))
  (dolist (version '("0.1.0-alpha.2" "0.1.0-alpha.20" "0.0.9"))
    (kremvax-test--with-stand-in
      (kremvax-test--reply "version" (format "{\"version\":\"%s\",\"features\":[\"json\"]}" version))
      (should-error (kremvax--check-version) :type 'user-error))))

(ert-deftest kremvax-test-version-checked-once ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax--check-version)
    (kremvax--check-version)
    (should (equal (kremvax-test--calls) '("--json version")))))

(defun kremvax-test--no-identity ()
  "Have the stand-in say there is no identity, until one is made."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "profile.once" (kremvax-test--json "not-initialized") 1)
  (kremvax-test--reply "profile" (kremvax-test--json "profile"))
  (kremvax-test--reply "init" (kremvax-test--json "init"))
  (kremvax-test--reply "profile-set" (kremvax-test--json "profile"))
  (kremvax-test--reply "groups" "{\"mode\":\"everyone\",\"groups\":[]}"))

(defmacro kremvax-test--answering (choices strings &rest body)
  "Run BODY, answering questions with CHOICES and read strings with STRINGS."
  (declare (indent 2) (debug t))
  `(let ((choices ,choices)
         (strings ,strings))
     (cl-letf (((symbol-function 'read-multiple-choice)
                (lambda (_prompt options &rest _) (assq (pop choices) options)))
               ((symbol-function 'read-string)
                (lambda (&rest _) (pop strings))))
       ,@body)))

(ert-deftest kremvax-test-make-identity ()
  (kremvax-test--with-stand-in
    (kremvax-test--no-identity)
    (kremvax-test--answering (list ?n ?o) (list "carol" "ws://127.0.0.1:7780")
      (kremvax))
    (should (equal (kremvax-test--calls)
                   '("--json version"
                     "--json profile"
                     "--json init --relay ws://127.0.0.1:7780"
                     "--json profile set --name carol"
                     "--json profile"
                     "--json groups")))
    (should (equal (kremvax--profile-name) "carol"))
    (with-current-buffer "*kremvax*"
      (should (string-match-p "You follow no groups yet\\.  U subscribes to one"
                              (buffer-string)))
      (should (string-match-p (concat "\n\nYour secret key is in "
                                      "/home/carol/\\.local/share/kremvax/secret\\.key\\.\n"
                                      "Keep a backup: whoever has it can post as you\\.\n\\'")
                              (buffer-string))))))

(ert-deftest kremvax-test-make-identity-key-file-once ()
  (kremvax-test--with-stand-in
    (kremvax-test--no-identity)
    (kremvax-test--answering (list ?n ?o) (list "carol" "ws://127.0.0.1:7780")
      (kremvax))
    (with-current-buffer "*kremvax*"
      (revert-buffer)
      (should (string-match-p "Your secret key is in" (buffer-string))))
    (kremvax)
    (with-current-buffer "*kremvax*"
      (should (string-match-p "You follow no groups yet" (buffer-string)))
      (should-not (string-match-p "secret key" (buffer-string))))))

(ert-deftest kremvax-test-make-identity-syncs ()
  (kremvax-test--with-stand-in
    (kremvax-test--no-identity)
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (let ((kremvax-sync-on-start t))
      (should (member "Made your identity, npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6; syncing"
                      (kremvax-test--messages
                        (kremvax-test--answering (list ?n ?o) (list "carol" "ws://127.0.0.1:7780")
                          (kremvax))
                        (kremvax-test--wait-for-sync)))))
    (with-current-buffer "*kremvax*"
      (should-not (buffer-modified-p)))))

(ert-deftest kremvax-test-make-identity-public ()
  (kremvax-test--with-stand-in
    (kremvax-test--no-identity)
    (kremvax-test--answering (list ?n ?p) (list "")
      (kremvax))
    (should (equal (seq-take (kremvax-test--calls) 4)
                   '("--json version" "--json profile" "--json init" "--json profile")))))

(ert-deftest kremvax-test-identity-key-i-have ()
  (kremvax-test--with-stand-in
    (kremvax-test--no-identity)
    (let ((kremvax-home "/tmp/kremvax-test/dave"))
      (kremvax-test--answering (list ?k) nil
        (let ((err (should-error (kremvax) :type 'user-error)))
          (should (string-match-p
                   "run `kremvax --home /tmp/kremvax-test/dave init --import' in a terminal"
                   (cadr err))))))
    (should-not (seq-find (lambda (call) (string-match-p "init" call))
                          (kremvax-test--calls)))))

(ert-deftest kremvax-test-identity-not-now ()
  (kremvax-test--with-stand-in
    (kremvax-test--no-identity)
    (kremvax-test--answering (list ?q) nil
      (should-error (kremvax) :type 'user-error))
    (should-not (get-buffer "*kremvax*"))))

(ert-deftest kremvax-test-whoami ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "whoami" (kremvax-test--json "whoami"))
    (kremvax-test--reply "profile" (kremvax-test--json "profile"))
    (should (equal (kremvax-test--messages (kremvax-whoami))
                   '("You are carol (npub1qkpw27…kev6); secret key in /home/carol/.local/share/kremvax/secret.key")))
    (should (equal (kremvax-test--calls)
                   '("--json version" "--json whoami" "--json profile")))))

(ert-deftest kremvax-test-whoami-no-name ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "whoami" (kremvax-test--json "whoami"))
    (kremvax-test--reply
     "profile"
     "{\"pubkey\":\"0582e57a\",\"npub\":\"npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6\",\"name\":null,\"display_name\":null,\"about\":null,\"picture\":null}")
    (should (string-prefix-p
             "You are npub1qkpw27…kev6; secret key in "
             (car (kremvax-test--messages (kremvax-whoami)))))))

(ert-deftest kremvax-test-whoami-no-identity ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "whoami" (kremvax-test--json "not-initialized") 1)
    (let ((err (should-error (kremvax-whoami) :type 'user-error)))
      (should (equal (cadr err)
                     "Kremvax has no identity here yet: M-x kremvax offers to make one")))
    (should (equal (kremvax-test--calls) '("--json version" "--json whoami")))))

;;;; Groups

(ert-deftest kremvax-test-groups ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (with-current-buffer "*kremvax*"
      (should (derived-mode-p 'kremvax-groups-mode))
      (should (equal (buffer-string)
                     (concat
                      "         Replies to you    0 threads\n"
                      "         Likes               0 posts\n\n"
                      "      2  comp.lang.lisp    4 threads  64 posts hidden\n"
                      "      6  test.kremvax      2 threads  859 posts hidden\n")))
      (should (equal (kremvax--groups-header)
                     " Kremvax · carol · People you don't know: collapsed"))
      ;; Point starts on the first line with something unread.
      (should (equal (kremvax--group-at-point) "comp.lang.lisp"))
      (should (eq (get-text-property (search-forward "comp") 'face) 'kremvax-unread))
      (should (eq (get-text-property (search-forward "64") 'face) 'kremvax-hidden)))))

(ert-deftest kremvax-test-groups-header ()
  (kremvax-test--with-stand-in
    (with-temp-buffer
      (let ((kremvax--profile
             '((npub . "npub1nk86r54a08yux6d2m2ttlq8yyzgjna3tahv6vtdq74rnqukhk4kqjgeryq")))
            (kremvax--sync-status "synced 12:04"))
        (setq-local kremvax--groups '((mode . "everyone")))
        (setq-local kremvax--buffer-home "/tmp/kremvax-test/alice")
        (should (equal (kremvax--groups-header)
                       (concat " Kremvax · npub1nk86r5…eryq · People you don't know: shown"
                               " · synced 12:04 · home /tmp/kremvax-test/alice")))
        (setq kremvax--profile '((name . "100% \e[31mred")))
        (should (string-prefix-p " Kremvax · 100%% [31mred ·" (kremvax--groups-header)))))))

(ert-deftest kremvax-test-groups-next-unread ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply
     "groups"
     (concat "{\"mode\":\"everyone\",\"groups\":["
             "{\"group\":\"a.one\",\"threads\":1,\"posts\":1,\"unread\":0,\"hidden_threads\":0,\"hidden_posts\":0},"
             "{\"group\":\"b.two\",\"threads\":1,\"posts\":3,\"unread\":3,\"hidden_threads\":0,\"hidden_posts\":0},"
             "{\"group\":\"c.three\",\"threads\":1,\"posts\":1,\"unread\":0,\"hidden_threads\":0,\"hidden_posts\":0},"
             "{\"group\":\"d.four\",\"threads\":2,\"posts\":5,\"unread\":5,\"hidden_threads\":0,\"hidden_posts\":0}]}"))
    (kremvax)
    (with-current-buffer "*kremvax*"
      (goto-char (point-min))
      (kremvax-groups-next-unread)
      (should (equal (kremvax--group-at-point) "b.two"))
      (kremvax-groups-next-unread)
      (should (equal (kremvax--group-at-point) "d.four"))
      (should (equal (kremvax-test--messages (kremvax-groups-next-unread))
                     '("No more groups with unread posts")))
      (should (equal (kremvax--group-at-point) "d.four"))
      (kremvax-groups-previous-unread)
      (should (equal (kremvax--group-at-point) "b.two"))
      (kremvax-groups-previous-unread)
      (should (equal (kremvax--group-at-point) "b.two")))))

(ert-deftest kremvax-test-groups-redraw-keeps-place ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (with-current-buffer "*kremvax*"
      (forward-line 1)
      (should (equal (kremvax--group-at-point) "test.kremvax"))
      (kremvax-test--reply
       "groups"
       (concat "{\"mode\":\"everyone\",\"groups\":["
               "{\"group\":\"alt.new\",\"threads\":1,\"posts\":1,\"unread\":1,\"hidden_threads\":0,\"hidden_posts\":0},"
               "{\"group\":\"comp.lang.lisp\",\"threads\":1,\"posts\":1,\"unread\":0,\"hidden_threads\":0,\"hidden_posts\":0},"
               "{\"group\":\"test.kremvax\",\"threads\":1,\"posts\":1,\"unread\":0,\"hidden_threads\":0,\"hidden_posts\":0}]}"))
      (revert-buffer)
      (should (equal (kremvax--group-at-point) "test.kremvax"))
      (should (= (line-number-at-pos) 6))
      ;; Replies to you is a line of its own.
      (goto-char (point-min))
      (revert-buffer)
      (should (bobp)))))

(ert-deftest kremvax-test-seen-groups ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "browse" (kremvax-test--json "browse"))
    (let ((seen (kremvax--seen-groups)))
      (should (member "alt.folklore.computers" seen))
      (should (member "comp.lang.scheme" seen))
      (should-not (member "comp.lang.lisp" seen))
      (should-not (member "comp" seen)))))

(ert-deftest kremvax-test-subscribe ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "subscribe" (kremvax-test--json "subscribe"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (kremvax)
    (should (equal (kremvax-test--messages
                     (kremvax-subscribe "sci.math")
                     (kremvax-test--wait-for-sync))
                   '("Subscribed to sci.math; syncing to fetch its posts"
                     "Synced: 5 new posts")))
    (should (equal (kremvax-test--calls)
                   '("--json version" "--json profile" "--json groups"
                     "--json subscribe sci.math" "--json groups"
                     "--json sync" "--json groups")))))

(ert-deftest kremvax-test-subscribe-already ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "subscribe" "{\"group\":\"comp.lang.lisp\",\"changed\":false}")
    (should (equal (kremvax-test--messages (kremvax-subscribe "comp.lang.lisp"))
                   '("You already follow comp.lang.lisp")))
    (should-not (kremvax--syncing-p))))

(ert-deftest kremvax-test-subscribe-bad-name ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply
     "subscribe" "{\"error\":{\"kind\":\"error\",\"message\":\"character ' ' is not allowed\"}}" 1)
    (let ((err (should-error (kremvax-subscribe "Bad Name") :type 'user-error)))
      (should (equal (cadr err) "kremvax: character ' ' is not allowed")))))

(ert-deftest kremvax-test-unsubscribe ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "unsubscribe" (kremvax-test--json "unsubscribe"))
    (kremvax)
    (with-current-buffer "*kremvax*"
      (forward-line 1)
      (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
        (call-interactively #'kremvax-unsubscribe)))
    (should (equal (last (kremvax-test--calls) 2)
                   '("--json unsubscribe test.kremvax" "--json groups")))))

;;;; Syncing

(defun kremvax-test--parse (json)
  "Return JSON parsed the way `kremvax--run' does it."
  (json-parse-string json :object-type 'alist :null-object nil :false-object nil))

(ert-deftest kremvax-test-sync-summary ()
  (should (equal (kremvax--sync-summary (kremvax-test--parse (kremvax-test--json "sync")))
                 "Synced: 5 new posts"))
  (should (equal (kremvax--sync-summary
                  (kremvax-test--parse
                   (concat "{\"sent\":[\"a\",\"b\"],\"unsent\":[{\"id\":\"c\",\"error\":\"no\"}],\"new_posts\":3,"
                           "\"relays\":[{\"url\":\"wss://one\",\"connected\":true,\"accepted\":2,\"new\":3},"
                           "{\"url\":\"wss://two\",\"connected\":false,\"accepted\":0,\"new\":0}]}")))
                 "Synced: 3 new posts, 2 sent, 1 not sent, 1 relay not reached (M-x kremvax-sync-details)")))

(ert-deftest kremvax-test-sync-summary-nothing-to-read ()
  ;; A profile and a like of your post: 2 new to the relay, no post.
  (should (equal (kremvax--sync-summary
                  (kremvax-test--parse (kremvax-test--json "sync-nothing-to-read")))
                 "Synced: nothing new to read.  1 of your posts has new likes"))
  ;; A profile, a like and a reply.
  (should (equal (kremvax--sync-summary
                  (kremvax-test--parse (kremvax-test--json "sync-to-read")))
                 "Synced: 1 new post.  1 new reply to you.  1 of your posts has new likes")))

(ert-deftest kremvax-test-sync-summary-for-you ()
  ;; Four new replies and two new mentions, following no groups.
  (should (equal (kremvax--sync-summary
                  (kremvax-test--parse (kremvax-test--json "sync-replies")))
                 "Synced: 6 new posts.  4 new replies to you and 2 new mentions of you.  You follow no groups, so only replies to you and likes of your posts were fetched"))
  (should (equal (kremvax--sync-summary
                  (kremvax-test--parse (kremvax-test--json "sync-nothing")))
                 "Synced: nothing new.  You follow no groups, so only replies to you and likes of your posts were fetched"))
  (let ((summary (lambda (replies mentions)
                   (kremvax--sync-summary
                    (kremvax-test--parse
                     (format "{\"sent\":[\"a\"],\"unsent\":[],\"groups\":[\"comp.lang.lisp\"],\"replies\":%s,\"mentions\":%s,\"new_posts\":5,\"relays\":[{\"url\":\"wss://one\",\"connected\":true,\"accepted\":1,\"new\":7}]}"
                             replies mentions))))))
    (should (equal (funcall summary "[]" "[]") "Synced: 5 new posts, 1 sent"))
    (should (equal (funcall summary "[\"b\"]" "[]")
                   "Synced: 5 new posts, 1 sent.  1 new reply to you"))
    (should (equal (funcall summary "[]" "[\"b\"]")
                   "Synced: 5 new posts, 1 sent.  1 new mention of you"))
    (should (equal (funcall summary "[\"b\",\"c\"]" "[\"d\"]")
                   "Synced: 5 new posts, 1 sent.  2 new replies to you and 1 new mention of you"))))

(ert-deftest kremvax-test-sync ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync") nil nil 0.3)
    (let ((kremvax-sync-on-start t))
      (kremvax))
    (should (kremvax--syncing-p))
    ;; format-mode-line gives "" in batch Emacs, so this checks the parts.
    (with-current-buffer "*kremvax*"
      (should (equal mode-line-process '(:eval (kremvax--mode-line))))
      (should (equal (kremvax--mode-line) "[sync]"))
      (should (string-match-p " · syncing\\.\\.\\.$" (kremvax--groups-header))))
    (should (equal (kremvax-test--messages (kremvax-sync))
                   '("Kremvax is already syncing")))
    (kremvax-test--wait-for-sync)
    (should-not (kremvax--syncing-p))
    (should (string-match-p "\\`synced [0-9][0-9]:[0-9][0-9]\\'" kremvax--sync-status))
    (should (equal (kremvax--mode-line) ""))
    (should (equal (last (kremvax-test--calls) 2) '("--json sync" "--json groups")))
    (with-current-buffer "*kremvax sync*"
      (should (string-match-p "^ws://127\\.0\\.0\\.1:7791: 5 new, 0 already here$"
                              (buffer-string))))))

(ert-deftest kremvax-test-sync-unreached ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply
     "sync"
     (concat "{\"error\":{\"kind\":\"unreached\",\"message\":\"no relay could be reached\","
             "\"relays\":[{\"url\":\"ws://127.0.0.1:7791\",\"connected\":false,\"accepted\":0,"
             "\"received\":0,\"new\":0,\"duplicates\":0,\"invalid\":0,"
             "\"problems\":[\"could not connect: Connection refused (os error 111)\"],"
             "\"capped\":false}]}}")
     1)
    (should (equal (kremvax-test--messages
                     (kremvax-sync)
                     (kremvax-test--wait-for-sync))
                   '("Syncing..."
                     "Sync failed: No relay could be reached: ws://127.0.0.1:7791 (could not connect: Connection refused (os error 111))")))
    (should (string-match-p "\\`sync failed " kremvax--sync-status))
    (with-current-buffer "*kremvax sync*"
      (should (string-match-p "ws://127\\.0\\.0\\.1:7791: not reached\n  could not connect"
                              (buffer-string))))))

(ert-deftest kremvax-test-sync-again ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync") nil nil 0.3)
    (kremvax-sync)
    (should (equal (kremvax-test--messages (kremvax-sync "Subscribed to sci.math"))
                   '("Subscribed to sci.math; that starts when the sync running now ends")))
    (kremvax-test--wait-for-sync)
    (should (equal (kremvax-test--calls) '("--json version" "--json sync" "--json sync")))))

;;;; Relays that missed a post

(defun kremvax-test--sync (name &optional status)
  "Sync with what was recorded under NAME, and return the messages.
STATUS is the exit status of the sync."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "sync" (kremvax-test--json (concat "sync-" name)) status)
  (kremvax-test--reply "outbox" (kremvax-test--json (concat "outbox-" name)))
  (kremvax-test--messages
    (kremvax-sync)
    (kremvax-test--wait-for-sync)))

(defun kremvax-test--details ()
  "The lines of *kremvax sync* after its title and the empty line below it."
  (with-current-buffer "*kremvax sync*"
    (should (string-match-p "\\`Sync of [-0-9]+ [:0-9]+\n\n" (buffer-string)))
    (cddr (split-string (string-trim-right (buffer-string)) "\n"))))

(defconst kremvax-test--untaken-hint
  '(""
    "A relay that didn't take something is asked again after a day, for a week."
    "If it never does, `kremvax relay remove URL' in a terminal removes it.")
  "The end of a sync's details when a relay didn't take something.")

(ert-deftest kremvax-test-missed ()
  ;; Of three relays, one is down and one refuses every post.
  (kremvax-test--with-stand-in
    (dolist (text-quoting-style '(grave curve))
      (should (equal (kremvax-test--sync "missed")
                     '("Syncing..."
                       "Synced: nothing new, 2 sent, 1 relay not reached, 1 relay didn't take them all (M-x kremvax-sync-details)")))
      (should (equal (kremvax-test--details)
                     `("ws://127.0.0.1:7791: 0 new, 2 already here"
                       "ws://127.0.0.1:7792: not reached"
                       "  could not connect: Connection refused (os error 111)"
                       "  still lacks 2 of your posts or updates, which it gets once it is reached"
                       "ws://127.0.0.1:7793: 0 new, 0 already here"
                       "  still lacks 2 of your posts or updates"
                       "  last problem: blocked: this relay takes posts from its members only"
                       ,@kremvax-test--untaken-hint))))))

(ert-deftest kremvax-test-missed-caught-up ()
  ;; The one that was down is back.  The other still refuses, which was
  ;; said when the posts were sent.
  (kremvax-test--with-stand-in
    (should (equal (kremvax-test--sync "caught-up")
                   '("Syncing..." "Synced: nothing new, 1 relay caught up")))
    (should (equal (kremvax-test--details)
                   `("ws://127.0.0.1:7791: 0 new, 2 already here"
                     "ws://127.0.0.1:7792: 0 new, 2 already here"
                     "  took 2 of your posts or updates that it had missed"
                     "ws://127.0.0.1:7793: 0 new, 0 already here"
                     "  still lacks 2 of your posts or updates"
                     "  last problem: blocked: this relay takes posts from its members only"
                     ,@kremvax-test--untaken-hint)))))

(ert-deftest kremvax-test-missed-caught-up-and-sent ()
  ;; It took the new post too, which isn't one it had missed.
  (kremvax-test--with-stand-in
    (should (equal (kremvax-test--sync "caught-up-sent")
                   '("Syncing..."
                     "Synced: nothing new, 1 sent, 1 relay didn't take it, 1 relay caught up (M-x kremvax-sync-details)")))
    (should (member "  took 1 of your posts or updates that it had missed"
                    (kremvax-test--details)))))

(ert-deftest kremvax-test-missed-refused-then-down ()
  (kremvax-test--with-stand-in
    (should (equal (kremvax-test--sync "refused-down")
                   '("Syncing..."
                     "Synced: nothing new, 1 relay not reached (M-x kremvax-sync-details)")))
    (should (equal (seq-drop (kremvax-test--details) 2)
                   `("ws://127.0.0.1:7793: not reached"
                     "  could not connect: Connection refused (os error 111)"
                     "  still lacks 4 of your posts or updates"
                     "  last problem: blocked: this relay takes posts from its members only"
                     ,@kremvax-test--untaken-hint)))))

(ert-deftest kremvax-test-missed-silent ()
  ;; A relay that never answers hasn't refused.
  (kremvax-test--with-stand-in
    (should (equal (kremvax-test--sync "silent")
                   '("Syncing..."
                     "Synced: nothing new, 2 sent, 1 relay didn't take them all (M-x kremvax-sync-details)")))
    (should (member "  last problem: timeout" (kremvax-test--details)))))

(ert-deftest kremvax-test-not-sent-refused ()
  ;; No relay took it, so it is named, and isn't among what one missed.
  (kremvax-test--with-stand-in
    (should (equal (kremvax-test--sync "refused")
                   '("Syncing..."
                     "Synced: nothing new, 1 not sent, 2 relays not reached (M-x kremvax-sync-details)")))
    (should (equal (seq-drop (kremvax-test--details) 4)
                   `("ws://127.0.0.1:7793: 0 new, 0 already here"
                     "  still lacks 4 of your posts or updates"
                     "  last problem: blocked: this relay takes posts from its members only"
                     ""
                     "Not sent yet; tried again at the next sync:"
                     "  Thread in test.kremvax: \"Nobody takes this\""
                     "    ws://127.0.0.1:7793: blocked: this relay takes posts from its members only"
                     ,@kremvax-test--untaken-hint)))))

(ert-deftest kremvax-test-not-sent-offline ()
  (kremvax-test--with-stand-in
    (should (string-prefix-p "Sync failed: No relay could be reached: "
                             (cadr (kremvax-test--sync "offline" 1))))
    (let ((details (kremvax-test--details)))
      (should (member "  still lacks 4 of your posts or updates" details))
      (should (member "  Thread in test.kremvax: \"Nobody takes this\"" details))
      (should (member "    no relay is connected" details)))))

(ert-deftest kremvax-test-missed-counts ()
  (let ((summary (lambda (sent missed &rest accepted)
                   (kremvax--sync-summary
                    `((sent . ,sent)
                      (relays . ,(seq-map-indexed
                                  (lambda (n index)
                                    `((url . ,(format "wss://%d" index)) (connected . t)
                                      (accepted . ,n) (new . 0)))
                                  accepted)))
                    `((items . []) (missed . ,missed))))))
    (should (equal (funcall summary ["a"] [] 1 1) "Synced: nothing new, 1 sent"))
    (should (equal (funcall summary ["a"] [((relay . "wss://1") (items . 1)) ((relay . "wss://2") (items . 1))]
                            1 0 0)
                   "Synced: nothing new, 1 sent, 2 relays didn't take it (M-x kremvax-sync-details)"))
    (should (equal (funcall summary [] [] 0 3 1) "Synced: nothing new, 2 relays caught up"))
    ;; It took some of what it had missed, and then no more.
    (should (equal (funcall summary [] [((relay . "wss://1") (items . 1))] 0 2)
                   "Synced: nothing new"))))

(ert-deftest kremvax-test-missed-unknown ()
  ;; Without the outbox, nothing is said to have caught up.
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-caught-up"))
    (kremvax-test--reply "outbox" "" 3)
    (should (equal (kremvax-test--messages
                     (kremvax-sync)
                     (kremvax-test--wait-for-sync))
                   '("Syncing..." "Synced: nothing new")))
    (should (equal (length (kremvax-test--details)) 3))))

(ert-deftest kremvax-test-missed-timed-sync ()
  ;; A sync nobody asked for writes the details, and says nothing.
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (dolist (name '("missed" "caught-up"))
      (kremvax-test--reply "sync" (kremvax-test--json (concat "sync-" name)))
      (kremvax-test--reply "outbox" (kremvax-test--json (concat "outbox-" name)))
      (should-not (cl-letf (((symbol-function 'current-idle-time)
                             (lambda () (seconds-to-time 60))))
                    (kremvax-test--messages
                      (kremvax--sync-start t)
                      (kremvax-test--wait-for-sync))))
      (should (member (if (equal name "missed")
                          "  still lacks 2 of your posts or updates, which it gets once it is reached"
                        "  took 2 of your posts or updates that it had missed")
                      (kremvax-test--details))))))

(ert-deftest kremvax-test-sync-details-sync ()
  ;; g in the details syncs, as in every Kremvax buffer.
  (kremvax-test--with-stand-in
    (kremvax-test--sync "missed")
    (with-current-buffer "*kremvax sync*"
      (should (eq (key-binding "g") #'revert-buffer))
      (kremvax-test--reply "sync" (kremvax-test--json "sync-caught-up"))
      (kremvax-test--reply "outbox" (kremvax-test--json "outbox-caught-up"))
      (call-interactively #'revert-buffer))
    (kremvax-test--wait-for-sync)
    (should (member "  took 2 of your posts or updates that it had missed"
                    (kremvax-test--details)))))

;;;; People

(defun kremvax-test--thread (prefix)
  "Return the recorded thread with PREFIX at the start of its subject."
  (seq-find (lambda (thread) (string-prefix-p prefix (alist-get 'subject thread)))
            (alist-get 'threads (kremvax-test--parse (kremvax-test--json "threads")))))

(defun kremvax-test--author (prefix)
  "Return the author of the recorded thread with PREFIX in its subject."
  (alist-get 'author (kremvax-test--thread prefix)))

(ert-deftest kremvax-test-person-marks ()
  (should (equal (kremvax--person-marks (kremvax-test--author "Explaining")) "✓"))
  (should (equal (kremvax--person-marks (kremvax-test--author "SLIME")) ""))
  (let ((mara (kremvax--person-marks (kremvax-test--author "Macros"))))
    (should (equal mara "✓ via Guy Steele"))
    (should (eq (get-text-property 0 'face mara) 'kremvax-trusted))
    (should (equal (get-text-property 0 'help-echo mara)
                   "Trusted through others: you → Guy Steele → Mara Lindqvist")))
  (let ((copy (kremvax--person-marks (kremvax-test--author "Guy Steele has"))))
    (should (equal copy "✗ !"))
    (should (eq (get-text-property 0 'face copy) 'kremvax-distrusted))
    (should (eq (get-text-property 2 'face copy) 'kremvax-namesake))
    (should (equal (get-text-property 2 'help-echo copy)
                   "Not the Guy Steele you trust: the same name, another key"))))

(ert-deftest kremvax-test-person-cell ()
  (should (equal (kremvax--person-cell (kremvax-test--author "Macros") 34)
                 "Mara Lindqvist ✓ via Guy Steele   "))
  (let ((cell (kremvax--person-cell
               '((name . "Someone with a very long name indeed") (trusted . t) (via . []))
               20)))
    (should (= (string-width cell) 20))
    (should (string-suffix-p "… ✓" cell)))
  (should (equal (kremvax--person-cell
                  '((npub . "npub1c8g38a3p8mzm27gc2urt0uj8e8hlqex9zxh4453x78ahmsmdvnaq5ftkrd")
                    (via . []))
                  20)
                 "npub1c8g38a…tkrd    ")))

(ert-deftest kremvax-test-age ()
  (should (equal (kremvax--age 1000 1030) "now"))
  (should (equal (kremvax--age 1000 1300) "5m"))
  (should (equal (kremvax--age 1000 (+ 1000 (* 3 3600) 5)) "3h"))
  (should (equal (kremvax--age 1000 (+ 1000 (* 2 86400))) "2d"))
  (should (equal (kremvax--age 1000 (+ 1000 (* 10 86400)))
                 (format-time-string "%b %e" 1000)))
  (should (equal (kremvax--age 1000 (+ 1000 (* 400 86400)))
                 (format-time-string "%Y-%m-%d" 1000))))

;;;; Threads

(defun kremvax-test--open-threads (&optional json)
  "Open the thread list of comp.lang.lisp, from JSON or the recorded one."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "threads" (or json (kremvax-test--json "threads")))
  (kremvax-threads "comp.lang.lisp")
  (set-buffer "*kremvax: comp.lang.lisp*"))

(defun kremvax-test--lines ()
  "The lines of this buffer."
  (split-string (buffer-string) "\n" t))

(ert-deftest kremvax-test-threads ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (should (derived-mode-p 'kremvax-threads-mode))
    (should (equal (kremvax--threads-header)
                   " comp.lang.lisp · People you don't know: collapsed · subscribed"))
    (should (equal (kremvax-test--thread-at-point) "Macros vs. functions for DSLs"))
    (let ((lines (kremvax-test--lines)))
      (should (= (length lines) 7))
      (should (string-match-p "^   Subject +Started by +Replies  Last$" (nth 0 lines)))
      (should (string-match-p
               "^ ● Macros vs\\. functions for DSLs +Mara Lindqvist ✓ via Guy Steele +7  [0-9a-zA-Z ]+  \\+11 hidden$"
               (nth 1 lines)))
      (should (string-match-p "^ ● Explaining the condition system to a Ja…  Guy Steele ✓ "
                              (nth 2 lines)))
      (should (string-match-p "^ ● Lisp in Small Pieces" (nth 3 lines)))
      (should (string-match-p "^ ● Tail calls in SBCL" (nth 4 lines)))
      (should (equal (nth 5 lines) " ── 5 threads from people you don't know: RET shows them"))
      (should (equal (nth 6 lines) " ── 1 thread you muted: RET shows it")))
    (goto-char (point-min))
    (forward-line 1)
    (should (eq (get-text-property (point) 'face) nil))
    (should (eq (get-text-property (1+ (point)) 'face) 'kremvax-unread))
    (should (string-prefix-p "ba239d49" (get-text-property (point) 'kremvax-thread)))
    (should (equal (kremvax-test--calls) '("--json version" "--json threads comp.lang.lisp")))))

(ert-deftest kremvax-test-threads-unfold ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (goto-char (point-min))
    (search-forward "── 5 threads")
    (kremvax-threads-open)
    (should (get-text-property (line-beginning-position) 'kremvax-fold))
    (let ((lines (kremvax-test--lines)))
      (should (= (length lines) 12))
      (should (equal (nth 5 lines) " ── 5 threads from people you don't know: RET hides them"))
      (should (string-match-p "^ ● Guy Steele has a new key +Guy Steele ✗ ! " (nth 6 lines)))
      (should (string-match-p "^ ● SLIME or Sly in 2026\\? +Ines Kowalczyk " (nth 10 lines))))
    (search-forward "── 1 thread you muted")
    (kremvax-threads-open)
    (should (string-match-p "^ ● LOOP or ITERATE\\? .* +\\+7 hidden  (you muted this thread)$"
                            (car (last (kremvax-test--lines)))))
    (goto-char (point-min))
    (search-forward "── 5 threads")
    (kremvax-threads-open)
    (should (= (length (kremvax-test--lines)) 8))
    (should (equal (kremvax-test--calls) '("--json version" "--json threads comp.lang.lisp")))))

(ert-deftest kremvax-test-threads-open-thread ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (goto-char (point-min))
    (forward-line 1)
    (kremvax-test--reply "show" (kremvax-test--json "show-new"))
    (let ((id (get-text-property (point) 'kremvax-thread)))
      (kremvax-threads-open)
      (should (member (concat "--json show " id) (kremvax-test--calls))))
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (should (equal (car (last (kremvax-test--calls))) "--json threads comp.lang.lisp"))
    (with-current-buffer "*kremvax: comp.lang.lisp*"
      (goto-char (point-min))
      (should-error (kremvax-threads-open) :type 'user-error))))

(defun kremvax-test--threads-json (subscribed &rest unread)
  "A thread list with threads named Thread 1, Thread 2 and so on.
UNREAD holds how many unread posts each has, and SUBSCRIBED says
whether the group is followed."
  (let ((n 0))
    (concat
     "{\"group\":\"comp.lang.lisp\",\"subscribed\":" (if subscribed "true" "false")
     ",\"mode\":\"everyone\",\"threads\":["
     (mapconcat
      (lambda (count)
        (setq n (1+ n))
        (format (concat "{\"id\":\"%064d\",\"author\":{\"pubkey\":\"0\",\"npub\":\"npub1x\","
                        "\"name\":\"Ada\",\"trusted\":false,\"via\":[],\"distrusted\":false,"
                        "\"shares_trusted_name\":false},\"subject\":\"Thread %d\","
                        "\"created_at\":1000,\"last_post_at\":1000,\"replies\":1,\"unread\":%d,"
                        "\"muted_replies\":0,\"hidden_replies\":0,\"muted\":null,\"hidden\":false}")
                n n count))
      unread ",")
     "]}")))

(defun kremvax-test--thread-at-point ()
  "The subject of the thread on this line."
  (and (get-text-property (line-beginning-position) 'kremvax-thread)
       (string-trim (buffer-substring (+ 3 (line-beginning-position))
                                      (+ 3 (line-beginning-position) 40)))))

(ert-deftest kremvax-test-threads-next ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads (kremvax-test--threads-json t 0 1 0 2))
    (should (equal (kremvax-test--thread-at-point) "Thread 2"))
    (kremvax-threads-next-unread)
    (should (equal (kremvax-test--thread-at-point) "Thread 4"))
    (should (equal (kremvax-test--messages (kremvax-threads-next-unread))
                   '("No more threads with unread posts")))
    (kremvax-threads-previous)
    (should (equal (kremvax-test--thread-at-point) "Thread 3"))
    (kremvax-threads-previous-unread)
    (should (equal (kremvax-test--thread-at-point) "Thread 2"))
    (should (equal (kremvax-test--messages (kremvax-threads-previous-unread))
                   '("No earlier threads with unread posts")))
    (kremvax-threads-previous)
    (should (equal (kremvax-test--thread-at-point) "Thread 1"))
    (should (equal (kremvax-test--messages (kremvax-threads-previous))
                   '("No earlier threads")))
    (kremvax-threads-next)
    (kremvax-threads-next)
    (kremvax-threads-next)
    (should (equal (kremvax-test--thread-at-point) "Thread 4"))
    (should (equal (kremvax-test--messages (kremvax-threads-next))
                   '("No more threads")))))

(ert-deftest kremvax-test-threads-not-subscribed ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads
     "{\"group\":\"comp.lang.lisp\",\"subscribed\":false,\"mode\":\"everyone\",\"threads\":[]}")
    (should (equal (kremvax--threads-header)
                   " comp.lang.lisp · People you don't know: shown · not subscribed"))
    (should (equal (buffer-string)
                   (concat "You don't follow comp.lang.lisp, so a sync doesn't bring its new posts.\n"
                           "S looks for them now, u subscribes.  Replies to you arrive either way.\n"
                           "\nNo threads seen in comp.lang.lisp yet.\n")))
    (kremvax-test--reply "subscribe" "{\"group\":\"comp.lang.lisp\",\"changed\":true}")
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (kremvax-threads-toggle-subscription)
    (kremvax-test--wait-for-sync)
    (should (equal (cddr (kremvax-test--calls))
                   '("--json subscribe comp.lang.lisp" "--json threads comp.lang.lisp"
                     "--json sync" "--json threads comp.lang.lisp")))))

(ert-deftest kremvax-test-threads-unsubscribe ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (kremvax-test--reply "unsubscribe" "{\"group\":\"comp.lang.lisp\",\"changed\":true}")
    (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
      (kremvax-threads-toggle-subscription))
    (should (equal (cddr (kremvax-test--calls))
                   '("--json unsubscribe comp.lang.lisp" "--json threads comp.lang.lisp")))))

(ert-deftest kremvax-test-threads-bad-group ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply
     "threads" "{\"error\":{\"kind\":\"error\",\"message\":\"character ' ' is not allowed\"}}" 1)
    (let ((err (should-error (kremvax-threads "Bad Name") :type 'user-error)))
      (should (equal (cadr err) "kremvax: character ' ' is not allowed")))
    (should-not (get-buffer "*kremvax: Bad Name*"))))

(ert-deftest kremvax-test-groups-open-and-quit ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "threads" (kremvax-test--json "threads"))
    (kremvax)
    (with-current-buffer "*kremvax*"
      (kremvax-groups-open))
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))
    (with-current-buffer "*kremvax: comp.lang.lisp*"
      (kremvax-threads-quit))
    (should-not (get-buffer "*kremvax: comp.lang.lisp*"))
    (should (eq (window-buffer) (get-buffer "*kremvax*")))
    (with-current-buffer "*kremvax*"
      (goto-char (point-max))
      (should-error (kremvax-groups-open) :type 'user-error))))

;;;; Reading mode

(ert-deftest kremvax-test-reading-mode ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "threads" (kremvax-test--json "threads"))
    (kremvax-test--reply "reading-mode" (kremvax-test--json "reading-mode"))
    (kremvax)
    (kremvax-threads "comp.lang.lisp")
    (should (equal (kremvax-test--messages
                     (kremvax-test--answering (list ?c) nil
                       (call-interactively #'kremvax-reading-mode)))
                   '("People you don't know: collapsed")))
    (let ((calls (nthcdr 4 (kremvax-test--calls))))
      (should (equal (seq-take calls 2)
                     '("--json reading-mode" "--json reading-mode collapse")))
      (should (member "--json groups" calls))
      (should (member "--json threads comp.lang.lisp" calls)))
    (kremvax-test--reply "reading-mode" "{\"mode\":\"collapse\",\"changed\":false}")
    (should (equal (kremvax-test--messages (kremvax-reading-mode "collapse"))
                   '("People you don't know were already collapsed")))))

;;;; A thread

(defun kremvax-test--open-thread (json &optional more)
  "Open a thread, which the stand-in prints as the recorded JSON.
MORE, a function, may set up more replies first."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "show" (kremvax-test--json json))
  (when more (funcall more))
  (kremvax-thread-show "fcf5629e")
  (set-buffer "*kremvax thread*"))

(defun kremvax-test--find (text)
  "Go to the start of the line with TEXT in this buffer."
  (goto-char (point-min))
  (search-forward text)
  (beginning-of-line))

(ert-deftest kremvax-test-thread-collapse ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-collapse")
    (should (derived-mode-p 'kremvax-thread-mode))
    (should (equal (kremvax--thread-header)
                   " comp.lang.lisp · People you don't know: collapsed"))
    (let ((lines (kremvax-test--lines)))
      (should (equal (nth 0 lines) "Explaining the condition system to a Java programmer"))
      (should (string-match-p "\\`Guy Steele ✓ · 2026-12-1[45] [0-9:]+\\'" (nth 1 lines)))
      (should (equal (nth 2 lines) "How do you explain restarts to someone who only knows try/catch?"))
      (should (equal (nth 3 lines) "Kaz Ito · muted: RET shows it"))
      (should (equal (nth 4 lines) "(2 posts from people you don't know: RET shows them)"))
      (should (string-match-p "\\`alice · .* · not sent yet\\'" (nth 5 lines)))
      (should (equal (nth 6 lines) "Subject: Restarts, for Java people"))
      (should (equal (nth 7 lines) "Think of a restart as a catch block the *caller* chooses."))
      (should (equal (nth 8 lines) "(3 posts from people you don't know: RET shows them)"))
      (should (string-match-p "\\`alice · .* · not sent yet\\'" (nth 9 lines)))
      (should (equal (nth 10 lines) "(deleted)"))
      (should (= (length lines) 11)))
    (kremvax-test--find "alice")
    (should (equal (get-text-property (point) 'line-prefix) "    "))
    (forward-line 1)
    (should (equal (get-text-property (point) 'line-prefix) "      "))
    (should (equal (get-text-property (point) 'wrap-prefix) "      "))))

(ert-deftest kremvax-test-thread-unfold ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-collapse")
    (kremvax-test--find "Kaz Ito")
    (kremvax-thread-toggle)
    (should (looking-at-p "Kaz Ito · .* · muted: RET hides it$"))
    (should (search-forward "The handler runs *before* the stack unwinds." nil t))
    (kremvax-test--find "(2 posts")
    (kremvax-thread-toggle)
    (should (looking-at-p "(2 posts from people you don't know: RET hides them)"))
    (let ((lines (kremvax-test--lines)))
      (should (= (length lines) 16))
      (should (string-match-p "\\`npub16gnqaf…9r57 · " (nth 6 lines)))
      (should (equal (nth 9 lines) "This.")))
    (kremvax-thread-toggle)
    (should (= (length (kremvax-test--lines)) 12))
    (kremvax-test--find "Guy Steele")
    (should-error (kremvax-thread-toggle) :type 'user-error)
    (should (= (length (kremvax-test--calls)) 2))))

(ert-deftest kremvax-test-thread-trusted ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-trusted")
    (should (equal (kremvax--thread-header)
                   (concat " comp.lang.lisp · People you don't know: left out"
                           " · 5 posts from people you don't know left out: A shows them")))
    (should-not (string-search "people you don't know: RET" (buffer-string)))
    (kremvax-thread-toggle-all)
    (should (equal (kremvax--thread-header)
                   " comp.lang.lisp · People you don't know: left out · everything shown: A goes back"))
    (should (= (length (seq-filter (lambda (line) (string-match-p " · 2026-" line))
                                   (kremvax-test--lines)))
               9))
    (kremvax-thread-toggle-all)
    (should (= (length (seq-filter (lambda (line) (string-match-p " · 2026-" line))
                                   (kremvax-test--lines)))
               3))))

(ert-deftest kremvax-test-thread-new-posts ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread
     "show-new"
     (lambda ()
       (kremvax-test--reply "show.once" (kremvax-test--json "show-new"))
       (kremvax-test--reply "show" (string-replace "\"unread\":true" "\"unread\":false"
                                                   (kremvax-test--json "show-new")))))
    (should (looking-at-p "Gerry Sussman ✓ via Guy Steele · .* · new$"))
    (should (eq (get-text-property (- (line-end-position) 1) 'face) 'kremvax-new))
    (revert-buffer)
    (should (string-search "· new\n" (buffer-string)))
    (goto-char (point-min))
    (kremvax-thread-next-new)
    (should (looking-at-p "Gerry Sussman"))
    (should (equal (kremvax-test--messages (kremvax-thread-next-new))
                   '("No more new posts")))
    (should (equal (kremvax-test--calls)
                   '("--json version" "--json show fcf5629e" "--json show d03c1b71f7077eda4bad83b661d7ed862bf4a1291a4cbc267368b5a03b42ea7f")))))

(ert-deftest kremvax-test-thread-body ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-macros")
    (let ((text (buffer-string)))
      (should (= (length (seq-filter
                          (lambda (line) (string-prefix-p "Subject: Reader macros" line))
                          (split-string text "\n")))
                 1)))
    (kremvax-test--find "(defstep compile")
    (should (eq (get-text-property (point) 'face) 'kremvax-code))
    (kremvax-test--find "> Do you reach for")
    (should (eq (get-text-property (point) 'face) 'kremvax-quote))
    (goto-char (point-min))
    (search-forward "`register-step`")
    (should (memq 'kremvax-code (ensure-list (get-text-property (1- (point)) 'face))))
    (goto-char (point-min))
    (search-forward "https://flood.example")
    (should (seq-find (lambda (overlay) (overlay-get overlay 'goto-address))
                      (overlays-at (1- (point)))))))

(ert-deftest kremvax-test-thread-clean ()
  (should (equal (kremvax--body-text (concat "red \e[31mtext" (string #x202e) " here\r\n\n"))
                 "red [31mtext here"))
  (should (equal (kremvax--body-text nil) "(deleted)")))

(defun kremvax-test--faces (text)
  "The faces of the last character of the next TEXT in this buffer, as a list."
  (search-forward text)
  (ensure-list (get-text-property (1- (point)) 'face)))

(ert-deftest kremvax-test-mentions ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-mentions")
    ;; An emoji and a control character come before the first mention.
    (should (equal (seq-drop (kremvax-test--lines) 2)
                   '("🎉 [1mAsk @nooga ✓, not @nooga (not the nooga you trust), who only borrowed the name."
                     "@Mara Lindqvist ✓ knows too, and so does @npub1jugydm…lsgv. Not @Rex ✗."
                     "@ada, what do you think?"
                     "> quoted: @nooga ✓, he said"
                     "In code a link stays as typed: `nostr:npub1h86wnhejfxhjwzadgs9wd08n6sdgrr877efj67577r5xyea9tqts848uw8`")))
    (goto-char (point-min))
    (should (equal (kremvax-test--faces "Ask @nooga") '(kremvax-author)))
    (should (equal (kremvax-test--faces " ✓") '(kremvax-trusted)))
    (should (null (kremvax-test--faces ", not")))
    (should (equal (kremvax-test--faces "you trust)") '(kremvax-namesake)))
    (should (equal (kremvax-test--faces "@Rex ✗") '(kremvax-distrusted)))
    ;; In a quote, the quote's face goes under a mention's.
    (should (equal (kremvax-test--faces "> quoted") '(kremvax-quote)))
    (should (equal (kremvax-test--faces "@nooga") '(kremvax-author kremvax-quote)))
    (should (equal (kremvax-test--faces " ✓") '(kremvax-trusted kremvax-quote)))
    (should (equal (kremvax-test--faces " he") '(kremvax-quote)))))

(ert-deftest kremvax-test-mention-tooltips ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-mentions")
    (goto-char (point-min))
    (let ((tips nil) match)
      (while (setq match (text-property-search-forward 'kremvax-mention nil nil))
        (push (get-text-property (prop-match-beginning match) 'help-echo) tips)
        (should (equal (car tips) (get-text-property (1- (prop-match-end match)) 'help-echo))))
      (should (equal (nreverse tips)
                     '("nooga (npub1h86wnh…8uw8).  You trust them"
                       "nooga (npub1n6m9tg…pmvh).  Not the nooga you trust: the same name, another key"
                       "Mara Lindqvist (npub1c6pp94…x0ct).  Trusted through others: you → nooga → Mara Lindqvist"
                       "npub1jugydm…lsgv"
                       "Rex (npub19zfrdk…f8p5).  You don't trust them"
                       "ada (npub1dmnjqj…8ma7)"
                       "nooga (npub1h86wnh…8uw8).  You trust them"))))))

(ert-deftest kremvax-test-mention-copy-npub ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-mentions")
    (goto-char (point-min))
    (let ((kill-ring nil))
      (search-forward "not @nooga")
      (should (equal (kremvax-test--messages (kremvax-thread-copy-npub))
                     '("Copied nooga's npub, npub1n6m9tgqzza030h086e34rkupgh9k3vx7u8lfa8ghm4dx68ufcams3apmvh")))
      (should (equal (car kill-ring) "npub1n6m9tgqzza030h086e34rkupgh9k3vx7u8lfa8ghm4dx68ufcams3apmvh"))
      ;; Beside the mention, it is the author's.
      (search-forward "borrowed")
      (kremvax-thread-copy-npub)
      (should (equal (car kill-ring) "npub1v2mgj0hhltl85w47f369380u67qyxf3m3enardl32zkjd9uhy7xqtnqcxl")))
    ;; The keys for trust still act on the author.
    (goto-char (point-min))
    (search-forward "not @nooga")
    (should (equal (kremvax--person-name (plist-get (kremvax--target) :author)) "Don Knuth"))))

(ert-deftest kremvax-test-mention-hostile-name ()
  (let ((body (kremvax--post-text
               '((id . "1") (body . "Hi X, ok")
                 (mentions . [((start . 3) (end . 4)
                               (person (name . "a\e[31m\n> b")
                                       (npub . "npub1aaaaaaaaaaaaaaaaaaaaaa")))])))))
    (should (equal body "Hi @a[31m > b, ok"))))

;;;; Older quotes
;;
;; In show-older-quotes.json, Don Knuth's post has one, with an emoji
;; and a control character before it; nooga's has one with a mention in
;; it; Alan Kay's second has two, the first after a line that ends in
;; spaces, and the second with no line saying whose words it holds.
;; Don Knuth deleted another post that had one.

(defun kremvax-test--post-lines (text)
  "The lines of the post with TEXT in it, but its first."
  (save-excursion
    (kremvax-test--find text)
    (let ((id (get-text-property (point) 'kremvax-post)))
      (goto-char (point-min))
      (let ((match (text-property-search-forward 'kremvax-post id t)))
        (cdr (split-string (string-trim-right
                            (buffer-substring-no-properties (prop-match-beginning match)
                                                            (prop-match-end match)))
                           "\n"))))))

(defconst kremvax-test--two-folded
  '("nooga wrote:"
    "> Don Knuth wrote: (older quotes: RET shows them)"
    "> Paper never crashed."
    ""
    "It jammed, though."
    ""
    "> (older quotes: RET shows them)"
    "> And the noise."
    ""
    "You got used to it.")
  "Alan Kay's second post in show-older-quotes.json, with both quotes folded.")

(defconst kremvax-test--two-open
  '("nooga wrote:"
    "> Don Knuth wrote: (older quotes: RET hides them)  "
    "> > Alan Kay wrote:"
    "> > > An ADM-3A."
    "> > > With a green screen."
    "> > > And no lower case."
    "> > Mine printed on paper."
    "> Paper never crashed."
    ""
    "It jammed, though."
    ""
    "> (older quotes: RET hides them)"
    "> > one"
    "> > two"
    "> > three"
    "> > four"
    "> And the noise."
    ""
    "You got used to it.")
  "Alan Kay's second post in show-older-quotes.json, with both quotes open.")

(ert-deftest kremvax-test-older-quotes ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-older-quotes")
    ;; What a post answers stays.
    (should (equal (kremvax-test--post-lines "An ADM-3A, @nooga ✓. The")
                   '("Grace Hopper wrote:"
                     "> Mine was a VT220, amber, borrowed from work."
                     "> It weighed as much as a small dog."
                     "> The keyboard was the best part."
                     "> I never quite returned it."
                     ""
                     "An ADM-3A, @nooga ✓. The arrow keys were on `h j k l`.")))
    (should (equal (kremvax-test--post-lines "🎉")
                   '("🎉 [1mAlan Kay wrote:"
                     "> Grace Hopper wrote: (older quotes: RET shows them)"
                     ">"
                     "> An ADM-3A, @nooga ✓. The arrow keys were on `h j k l`."
                     ""
                     "Mine printed on paper.")))
    ;; The mention in the older quote went with it.
    (should (equal (kremvax-test--post-lines "Paper never crashed, ")
                   '("Don Knuth wrote:"
                     "> 🎉 [1mAlan Kay wrote: (older quotes: RET shows them)"
                     ">"
                     "> Mine printed on paper."
                     ""
                     "Paper never crashed, @Alan Kay ✓!")))
    (should (equal (kremvax-test--post-lines "It jammed") kremvax-test--two-folded))
    (should (equal (kremvax-test--post-lines "(deleted)") '("(deleted)")))
    (should-not (string-search "nostr:" (buffer-string)))
    (goto-char (point-min))
    (should (equal (kremvax-test--faces "(older quotes") '(kremvax-hidden kremvax-quote)))
    ;; The whole line of a button is the quote's, and no other line.
    (should (equal (mapcar (lambda (line) (cddr (get-text-property 0 'kremvax-toggle line)))
                           (split-string (progn (kremvax-test--find "It jammed")
                                                (kremvax--post-text (kremvax--post-at-point)))
                                         "\n" t))
                   '(nil 0 nil nil 1 nil nil)))
    (should (equal (length (kremvax-test--calls)) 2))))

(ert-deftest kremvax-test-older-quotes-open ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-older-quotes")
    ;; From the first line of the post, where n goes.
    (kremvax-test--find "Paper never crashed, ")
    (goto-char (previous-single-property-change (point) 'kremvax-post))
    (should (looking-at-p "nooga ✓ · "))
    (kremvax-thread-toggle)
    (should (looking-at-p "nooga ✓ · "))
    (let ((open '("Don Knuth wrote:"
                  "> 🎉 [1mAlan Kay wrote: (older quotes: RET hides them)"
                  "> > Grace Hopper wrote:"
                  "> > > Mine was a VT220, amber, borrowed from work."
                  "> > > It weighed as much as a small dog."
                  "> > > The keyboard was the best part."
                  "> > > I never quite returned it."
                  "> >"
                  "> > An ADM-3A, @nooga ✓. The arrow keys were on `h j k l`."
                  ">"
                  "> Mine printed on paper."
                  ""
                  "Paper never crashed, @Alan Kay ✓!")))
      (should (equal (kremvax-test--post-lines "Paper never crashed, ") open))
      ;; The other posts are as they were.
      (should (equal (kremvax-test--post-lines "It jammed") kremvax-test--two-folded))
      ;; It stays open when the thread is read and drawn again.
      (revert-buffer)
      (should (equal (kremvax-test--post-lines "Paper never crashed, ") open)))
    (search-forward "> > An ADM-3A, @nooga")
    (should (equal (alist-get 'name (get-text-property (1- (point)) 'kremvax-mention)) "nooga"))
    (kremvax-test--find "Paper never crashed, ")
    (kremvax-thread-toggle)
    (should (equal (length (kremvax-test--post-lines "Paper never crashed, ")) 6))
    ;; Where nothing is folded, and nothing can be.
    (dolist (text '("Who remembers" "I never quite returned it." "(deleted)"))
      (kremvax-test--find text)
      (let ((err (should-error (kremvax-thread-toggle) :type 'user-error)))
        (should (equal (cadr err) "Nothing is folded here"))))))

(ert-deftest kremvax-test-older-quotes-several ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-older-quotes")
    (let ((lines (lambda () (kremvax-test--post-lines "It jammed")))
          (folded kremvax-test--two-folded)
          (open kremvax-test--two-open))
      ;; On the line of one, that one.
      (kremvax-test--find "> (older quotes: RET shows them)")
      (kremvax-thread-toggle)
      (should (looking-at-p "> (older quotes: RET hides them)$"))
      (should (equal (funcall lines) (append (seq-take folded 6) (seq-drop open 11))))
      ;; Elsewhere, all: first the rest opens, and then they fold.
      (kremvax-test--find "You got used to it.")
      (kremvax-thread-toggle)
      (should (equal (funcall lines) open))
      (kremvax-thread-toggle)
      (should (equal (funcall lines) folded))
      (kremvax-thread-toggle)
      (should (equal (funcall lines) open))
      ;; Inside an open one, that one too, and point goes to its button.
      (kremvax-test--find "> > > With a green")
      (forward-char 8)
      (kremvax-thread-toggle)
      (should (equal (funcall lines) (append (seq-take folded 6) (seq-drop open 11))))
      (should (looking-at-p "> Don Knuth wrote: (older quotes: RET shows them)$"))
      (dolist (text '("> > one" "> > three"))
        (kremvax-test--find text)
        (kremvax-thread-toggle)
        (should (looking-at-p "> (older quotes: RET shows them)$"))
        (should (equal (funcall lines) folded))
        (kremvax-thread-toggle)))))

(ert-deftest kremvax-test-older-quotes-keep-the-place ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-older-quotes")
    ;; Every line of the posts: opening and folding leaves point on it,
    ;; also below the quote, and on empty lines.
    (let ((places 0))
      (goto-char (point-min))
      (while (not (eobp))
        (let ((here (get-text-property (point) 'kremvax-line)))
          (when (and here (kremvax--older-quote-keys (kremvax--post-at-point)))
            (forward-char (min 1 (- (line-end-position) (point))))
            (let ((column (current-column)))
              (dotimes (_ 2)
                (kremvax-thread-toggle)
                (should (equal (get-text-property (line-beginning-position) 'kremvax-line) here))
                (should (= (current-column) column)))
              (setq places (1+ places)))))
        (forward-line 1))
      (should (= places 22)))
    ;; The window too.
    (save-window-excursion
      (set-window-buffer nil (current-buffer))
      (kremvax-test--find "It jammed")
      (set-window-start nil (point))
      (kremvax-thread-toggle)
      (should (looking-at-p "It jammed"))
      (should (= (window-start) (point))))))

(ert-deftest kremvax-test-older-quotes-click ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-older-quotes")
    (save-window-excursion
      (set-window-buffer nil (current-buffer))
      (goto-char (point-min))
      (search-forward "🎉")
      (search-forward "(older")
      (should (eq (get-text-property (point) 'mouse-face) 'highlight))
      (should (eq (key-binding [mouse-2] nil nil (point)) #'kremvax-thread-click))
      ;; Not on the rest of the line.
      (should-not (get-text-property (line-beginning-position) 'mouse-face))
      (let ((click (list 'mouse-2 (list (selected-window) (point) '(0 . 0) 0 nil (point)))))
        (goto-char (point-min))
        (kremvax-thread-click click)
        (should (equal (length (kremvax-test--post-lines "🎉")) 10))
        (should (string-suffix-p "(older quotes: RET hides them)"
                                 (buffer-substring (line-beginning-position)
                                                   (line-end-position))))))))

(ert-deftest kremvax-test-folded-lines-click ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-collapse")
    (dolist (text '("Kaz Ito · muted: RET shows it" "muted: RET hides it"
                    "(2 posts from people you don't know: RET shows them)"
                    "(2 posts from people you don't know: RET hides them)"))
      (goto-char (point-min))
      (search-forward text)
      (dolist (place (list (match-beginning 0) (1- (match-end 0))))
        (should (eq (get-text-property place 'mouse-face) 'highlight))
        (should (eq (key-binding [mouse-2] nil nil place) #'kremvax-thread-click)))
      (kremvax-thread-toggle)
      ;; Open it again for the next.
      (when (string-search "hides" text)
        (kremvax-thread-toggle)))))

(ert-deftest kremvax-test-older-quotes-and-other-keys ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-older-quotes")
    ;; The line of a quote is part of its post, folded or not.
    (dotimes (_ 2)
      (kremvax-test--find "> (older quotes")
      (should (equal (kremvax--person-name (plist-get (kremvax--target) :author)) "Alan Kay"))
      (should (equal (kremvax-test--messages (kremvax-who-likes)) '("No likes yet")))
      (kremvax-thread-toggle))))

(ert-deftest kremvax-test-older-quotes-muted ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-older-quotes")
    (setf (alist-get 'muted (aref (alist-get 'posts kremvax--show) 2)) t)
    (kremvax--thread-render)
    ;; On its first line, the muted post opens and folds; below that,
    ;; its older quote.
    (kremvax-test--find "Don Knuth · muted: RET shows it")
    (kremvax-thread-toggle)
    (should (looking-at-p "Don Knuth ✓ · .* · muted: RET hides it$"))
    (kremvax-test--find "Mine printed on paper.")
    (kremvax-thread-toggle)
    (should (equal (length (kremvax-test--post-lines "🎉")) 10))
    (kremvax-test--find "muted: RET hides it")
    (kremvax-thread-toggle)
    (should (looking-at-p "Don Knuth · muted: RET shows it$"))
    ;; Shown again, its quote is still open.
    (kremvax-thread-toggle)
    (should (equal (length (kremvax-test--post-lines "🎉")) 10))))

;;;; Moving in a thread

(ert-deftest kremvax-test-thread-moving ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (goto-char (point-min))
    (kremvax-thread-next-post)
    (should (looking-at-p "Guy Steele ✓"))
    (let ((err (should-error (kremvax-thread-parent) :type 'user-error)))
      (should (equal (cadr err) "This is the first post")))
    (kremvax-test--find "Subject: Restarts")
    (kremvax-thread-parent)
    (should (looking-at-p "Kaz Ito · muted: RET shows it"))
    (kremvax-thread-previous-post)
    (should (looking-at-p "Guy Steele ✓"))
    (should (equal (kremvax-test--messages (kremvax-thread-previous-post))
                   '("No earlier posts")))
    (kremvax-test--find "(deleted)")
    (should (equal (kremvax-test--messages (kremvax-thread-next-post))
                   '("No more posts")))
    (kremvax-thread-copy-id)
    (should (string-prefix-p "f2382081" (car kill-ring)))
    (kremvax-test--find "Kaz Ito")
    (kremvax-thread-copy-npub)
    (should (string-prefix-p "npub1" (car kill-ring)))))

(defun kremvax-test--thread-list (group &rest threads)
  "JSON for GROUP's thread list, with THREADS: lists of id, unread and hidden."
  (concat
   "{\"group\":\"" group "\",\"subscribed\":true,\"mode\":\"collapse\",\"threads\":["
   (mapconcat
    (lambda (thread)
      (format (concat "{\"id\":\"%s\",\"author\":{\"pubkey\":\"0\",\"npub\":\"npub1x\","
                      "\"name\":\"Ada\",\"trusted\":true,\"via\":[],\"distrusted\":false,"
                      "\"shares_trusted_name\":false},\"subject\":\"Thread %s\","
                      "\"created_at\":1000,\"last_post_at\":1000,\"replies\":1,\"unread\":%d,"
                      "\"muted_replies\":0,\"hidden_replies\":0,\"muted\":null,\"hidden\":%s}")
              (nth 0 thread) (nth 0 thread) (nth 1 thread) (if (nth 2 thread) "true" "false")))
    threads ",")
   "]}"))

(ert-deftest kremvax-test-thread-next-unread-thread ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-new")
    (kremvax-test--reply "threads" (kremvax-test--thread-list
                                    "comp.lang.lisp"
                                    '("before1" 1)
                                    '("hidden1" 3 t)
                                    '("d03c1b71f7077eda4bad83b661d7ed862bf4a1291a4cbc267368b5a03b42ea7f" 0)
                                    '("next1" 2)))
    (kremvax-thread-next-unread-thread)
    (should (member "--json show next1" (kremvax-test--calls)))
    (should-not (member "--json show before1" (kremvax-test--calls)))))

(ert-deftest kremvax-test-thread-next-group ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "threads" (kremvax-test--thread-list "comp.lang.lisp"))
    (kremvax-threads "comp.lang.lisp")
    (kremvax-test--open-thread "show-new")
    (kremvax-test--reply "threads.once" (kremvax-test--thread-list
                                         "comp.lang.lisp"
                                         '("d03c1b71f7077eda4bad83b661d7ed862bf4a1291a4cbc267368b5a03b42ea7f" 0)
                                         '("hidden1" 3 t)))
    (kremvax-test--reply "groups" (kremvax-test--json "groups"))
    (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                   '("No more unread threads in comp.lang.lisp; SPC goes on to test.kremvax")))
    (kremvax-test--reply "threads" (kremvax-test--thread-list
                                    "test.kremvax" '("say-hello" 0) '("nova" 2)))
    (with-current-buffer "*kremvax thread*"
      (kremvax-thread-next-unread-thread))
    (should (equal (last (kremvax-test--calls) 3)
                   '("--json threads test.kremvax" "--json show nova" "--json threads test.kremvax")))
    (with-current-buffer "*kremvax: test.kremvax*"
      (should (equal (get-text-property (line-beginning-position) 'kremvax-thread) "nova")))
    (should-not (get-buffer "*kremvax: comp.lang.lisp*"))))

(ert-deftest kremvax-test-thread-no-more ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-new")
    (kremvax-test--reply "threads" (kremvax-test--thread-list
                                    "comp.lang.lisp"
                                    '("d03c1b71f7077eda4bad83b661d7ed862bf4a1291a4cbc267368b5a03b42ea7f" 0)))
    (kremvax-test--reply "groups" "{\"mode\":\"collapse\",\"groups\":[{\"group\":\"comp.lang.lisp\",\"threads\":1,\"posts\":1,\"unread\":0,\"hidden_threads\":0,\"hidden_posts\":0}]}")
    (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                   '("No more unread posts")))))

(defconst kremvax-test--show-new
  "--json show d03c1b71f7077eda4bad83b661d7ed862bf4a1291a4cbc267368b5a03b42ea7f"
  "The call that shows the thread in show-new.json, and marks it read.")

(ert-deftest kremvax-test-thread-refresh ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-new")
    (kremvax--refresh-all)
    (should (equal (last (kremvax-test--calls) 1) (list kremvax-test--show-new)))
    ;; Out of sight, it isn't marked read.  With posts waiting there, it
    ;; stays as it is, and its header line counts them.
    (let ((text (buffer-string)))
      (set-window-buffer (selected-window) (get-buffer-create "*scratch*"))
      (kremvax-test--reply "show" (string-replace "Gerry Sussman" "Gerald"
                                                  (kremvax-test--json "show-new")))
      (kremvax--refresh-all)
      (should (equal (last (kremvax-test--calls) 2)
                     (list kremvax-test--show-new (concat kremvax-test--show-new " --peek"))))
      (should (equal (buffer-string) text))
      (should (string-search " · 1 new post here: g shows it" (kremvax--thread-header))))
    ;; With none waiting, it is drawn again.
    (kremvax-test--reply "show" (string-replace
                                 "\"unread\":true" "\"unread\":false"
                                 (string-replace "Gerry Sussman" "Gerald"
                                                 (kremvax-test--json "show-new"))))
    (kremvax--refresh-all)
    (should (string-search "Gerald" (buffer-string)))
    (should-not (string-search "Gerry" (buffer-string)))
    (should-not (string-search "new post" (kremvax--thread-header)))
    (should (= 1 (seq-count (lambda (call) (equal call kremvax-test--show-new))
                            (kremvax-test--calls))))))

(ert-deftest kremvax-test-thread-quit ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (kremvax-test--reply "show" (kremvax-test--json "show-new"))
    (kremvax-threads-open)
    (with-current-buffer "*kremvax thread*"
      (kremvax-thread-quit))
    (should-not (get-buffer "*kremvax thread*"))
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))))

;;;; Trust and mute
;;
;; The replies to trust and mute commands were recorded on other posts
;; than the ones in show.json and threads.json, so the messages name
;; the person in the reply, who may not be the author at point.

(defconst kremvax-test--thread-id
  "fcf5629e994c59a86357d9144b003bc403a72825549ea35defea9413e2f6dcbb"
  "The id of the thread in show.json.")

(defvar kremvax-test--questions nil
  "The questions asked in the last `kremvax-test--asking', oldest first.")

(defmacro kremvax-test--asking (answers &rest body)
  "Run BODY, answering `y-or-n-p' questions with ANSWERS, t or nil, in turn.
The questions go to `kremvax-test--questions'.  A question beyond
ANSWERS is an error."
  (declare (indent 1) (debug t))
  `(let ((answers ,answers))
     (setq kremvax-test--questions nil)
     (cl-letf (((symbol-function 'y-or-n-p)
                (lambda (prompt)
                  (setq kremvax-test--questions
                        (append kremvax-test--questions (list prompt)))
                  (when (> (length kremvax-test--questions) (length answers))
                    (error "Unexpected question: %s" prompt))
                  (nth (1- (length kremvax-test--questions)) answers))))
       ,@body)))

(defun kremvax-test--changed (name)
  "The recorded reply NAME, with `changed' false: nothing changed."
  (string-replace "\"changed\":true" "\"changed\":false" (kremvax-test--json name)))

(defun kremvax-test--post-id ()
  "The id of the post at point."
  (get-text-property (point) 'kremvax-post))

(ert-deftest kremvax-test-trust-keys ()
  (dolist (map (list kremvax-threads-mode-map kremvax-thread-mode-map))
    (should (eq (keymap-lookup map "t") #'kremvax-trust-author))
    (should (eq (keymap-lookup map "x") #'kremvax-distrust-author))
    (should (eq (keymap-lookup map "m") #'kremvax-mute-author))
    (should (eq (keymap-lookup map "M") #'kremvax-mute-thread))))

(ert-deftest kremvax-test-trust ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--reply "trust" (kremvax-test--json "trust"))
    (kremvax-test--find "npub16gnqaf")
    (forward-line 1)
    (should (equal (kremvax-test--asking nil
                     (kremvax-test--messages (kremvax-trust-author)))
                   '("You trust Kaz Ito; your trust list goes out with the next sync (g)")))
    (should (equal (last (kremvax-test--calls) 2)
                   (list "--json trust 9a7a486e61299c974497ed119b57d7412d3867d8ce063499b9462de67ef2d52a"
                         (concat "--json show " kremvax-test--thread-id))))
    ;; Redrawn, with point on the same line of the same post.
    (should (looking-at-p "Great post! Check my profile"))
    (should (string-prefix-p "9a7a486e" (kremvax-test--post-id)))
    (kremvax-test--reply "trust" (kremvax-test--changed "trust"))
    (should (equal (kremvax-test--messages (kremvax-trust-author))
                   '("You already trust Kaz Ito")))))

(ert-deftest kremvax-test-trust-redraws-everything ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "threads" (kremvax-test--json "threads"))
    (kremvax)
    (kremvax-threads "comp.lang.lisp")
    (kremvax-test--open-thread "show")
    (kremvax-test--reply "trust" (kremvax-test--json "trust"))
    (kremvax-test--find "bestnews368")
    (kremvax-trust-author)
    (let ((calls (cdr (member "--json trust 89542550d8f3d281749a8eeb4ec360a479a5f600d868ed7d58d1d60060487fe1"
                              (kremvax-test--calls)))))
      (should (= (length calls) 3))
      (should (member "--json groups" calls))
      (should (member "--json threads comp.lang.lisp" calls))
      (should (member (concat "--json show " kremvax-test--thread-id) calls)))))

(ert-deftest kremvax-test-trust-through-others ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-new")
    (should (looking-at-p "Gerry Sussman ✓ via Guy Steele"))
    (kremvax-test--reply "trust" (kremvax-test--json "trust-via"))
    (should (equal (kremvax-test--asking nil
                     (kremvax-test--messages (kremvax-trust-author)))
                   '("You trust Mara Lindqvist yourself now, not only through Guy Steele; your trust list goes out with the next sync (g)")))
    (should (member "--json trust d03c1b71f7077eda4bad83b661d7ed862bf4a1291a4cbc267368b5a03b42ea7f"
                    (kremvax-test--calls)))))

(ert-deftest kremvax-test-untrust ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "Guy Steele ✓")
    (kremvax-test--asking (list nil)
      (kremvax-trust-author))
    (should (equal kremvax-test--questions
                   '("Stop trusting Guy Steele (npub1cky0ha…u7gk)? ")))
    (should (= (length (kremvax-test--calls)) 2))
    (kremvax-test--reply "untrust" (kremvax-test--json "untrust"))
    (should (equal (kremvax-test--asking (list t)
                     (kremvax-test--messages (kremvax-trust-author)))
                   '("You no longer trust Kaz Ito; your trust list changes at the next sync (g)")))
    (should (member (concat "--json untrust " kremvax-test--thread-id) (kremvax-test--calls)))
    (kremvax-test--reply "untrust" (kremvax-test--json "untrust-via"))
    (should (equal (kremvax-test--asking (list t)
                     (kremvax-test--messages (kremvax-trust-author)))
                   '("You no longer trust Mara Lindqvist yourself, but still through Guy Steele; your trust list changes at the next sync (g)")))
    (kremvax-test--reply "untrust" (kremvax-test--changed "untrust"))
    (should (equal (kremvax-test--asking (list t)
                     (kremvax-test--messages (kremvax-trust-author)))
                   '("You didn't trust Kaz Ito yourself, so nothing changed")))))

(ert-deftest kremvax-test-trust-namesake ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "Guy Steele !")
    (kremvax-test--reply "trust" (kremvax-test--json "trust-namesake"))
    (let ((messages (kremvax-test--messages (kremvax-trust-author))))
      (should (equal messages
                     (list (concat "You trust Guy Steele (npub1f99hdq…24q8); your trust list goes out with the next sync (g)\n"
                                   "Careful: you also trust someone else called Guy Steele (npub1cky0ha…u7gk).  "
                                   "Anyone can copy a name: if npub1f99hdq…24q8 isn't the key they gave you, t undoes it"))))
      (should (eq (get-text-property (1+ (string-search "Careful" (car messages)))
                                     'face (car messages))
                  'kremvax-namesake)))
    (should (member "--json trust 84a9250039b1eab071d958f05b4c1547d64dd650e392c9eeb6bd9489c810f1d8"
                    (kremvax-test--calls)))))

(ert-deftest kremvax-test-namesake-warning ()
  (let ((person '((npub . "npub1f99hdq58hn74huaxa6kzp2a4sfx4ttrz7j8as6g2uulthaza6ptsaf24q8")
                  (name . "Guy Steele")))
        (others (vector
                 '((npub . "npub1cky0haf6t7dlxe2uljmp4ale0p5tdlzvrw2rtswntte70r4j3essmpu7gk")
                   (name . "Guy Steele") (trusted . t) (via . []))
                 '((npub . "npub1plqcx9jy0f5qrlujgxtgjcrynjvr6r2fma8f9g3fs9svtte0t6ss6tsetv")
                   (name . "Guy Steele") (trusted . t)
                   (via . [((name . "Mara Lindqvist")) ((name . "Kaz Ito"))])))))
    (with-temp-buffer
      (kremvax-thread-mode)
      (should-not (kremvax--namesake-warning person []))
      (should (string-prefix-p
               (concat "Careful: you also trust 2 other people called Guy Steele "
                       "(npub1cky0ha…u7gk; npub1plqcx9…setv, trusted through Mara Lindqvist → Kaz Ito).  ")
               (kremvax--namesake-warning person others))))))

(ert-deftest kremvax-test-trust-errors ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "alice")
    (kremvax-test--reply "trust" (kremvax-test--json "trust-self") 1)
    (let ((err (should-error (kremvax-trust-author) :type 'user-error)))
      (should (equal (cadr err) "kremvax: you can't trust yourself")))
    ;; On the subject: no post, though M can still mute the thread.
    (goto-char (point-min))
    (dolist (command (list #'kremvax-trust-author #'kremvax-distrust-author
                           #'kremvax-mute-author))
      (let ((err (should-error (funcall command) :type 'user-error)))
        (should (equal (cadr err) "No post here"))))
    (should (= (length (kremvax-test--calls)) 3))
    (kremvax-test--reply "mute-thread" (kremvax-test--json "mute-thread"))
    (kremvax-mute-thread)
    (should (member (concat "--json mute thread " kremvax-test--thread-id)
                    (kremvax-test--calls)))))

(ert-deftest kremvax-test-trust-sync-first ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "bestnews368")
    (kremvax-test--reply "trust" (kremvax-test--json "sync-first") 1)
    (let ((err (should-error (kremvax-test--asking (list nil) (kremvax-trust-author))
                             :type 'user-error)))
      (should (equal (cadr err)
                     "Kremvax must fetch your profile and trust list from your relays before it changes them: sync first")))
    (should (equal kremvax-test--questions
                   '("Kremvax must fetch your trust list from your relays before it changes it.  Sync now? ")))
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (should (equal (kremvax-test--asking (list t)
                     (kremvax-test--messages
                       (kremvax-trust-author)
                       (kremvax-test--wait-for-sync)))
                   '("Syncing; try again when it ends" "Synced: 5 new posts")))
    (should (equal (seq-remove (lambda (call) (string-prefix-p "--json show" call))
                               (kremvax-test--calls))
                   '("--json version"
                     "--json trust 89542550d8f3d281749a8eeb4ec360a479a5f600d868ed7d58d1d60060487fe1"
                     "--json trust 89542550d8f3d281749a8eeb4ec360a479a5f600d868ed7d58d1d60060487fe1"
                     "--json sync")))))

(ert-deftest kremvax-test-distrust ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "bestnews368")
    (kremvax-test--reply "distrust" (kremvax-test--json "distrust"))
    (should (equal (kremvax-test--asking nil
                     (kremvax-test--messages (kremvax-distrust-author)))
                   '("You don't trust Kaz Ito: nobody's trust counts for them.  Kept on this machine; nothing was published")))
    (should (member "--json distrust 89542550d8f3d281749a8eeb4ec360a479a5f600d868ed7d58d1d60060487fe1"
                    (kremvax-test--calls)))
    (kremvax-test--reply "distrust" (kremvax-test--changed "distrust"))
    (should (equal (kremvax-test--messages (kremvax-distrust-author))
                   '("You already don't trust Kaz Ito")))))

(ert-deftest kremvax-test-distrust-trusted ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "Guy Steele ✓")
    (kremvax-test--asking (list nil)
      (kremvax-distrust-author))
    (should (equal kremvax-test--questions
                   '("You trust Guy Steele (npub1cky0ha…u7gk): stop, and mark them as someone you don't trust? ")))
    (should (= (length (kremvax-test--calls)) 2))
    (kremvax-test--reply "distrust" (kremvax-test--json "distrust"))
    (should (equal (kremvax-test--asking (list t)
                     (kremvax-test--messages (kremvax-distrust-author)))
                   '("You don't trust Kaz Ito, and they are off your trust list, which changes at the next sync (g)")))
    (should (member (concat "--json distrust " kremvax-test--thread-id) (kremvax-test--calls)))))

(ert-deftest kremvax-test-undistrust ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply
     "show" (string-replace "\"distrusted\":false,\"shares_trusted_name\":true"
                            "\"distrusted\":true,\"shares_trusted_name\":true"
                            (kremvax-test--json "show")))
    (kremvax-thread-show "fcf5629e")
    (set-buffer "*kremvax thread*")
    (kremvax-test--find "Guy Steele ✗ !")
    (kremvax-test--reply "undistrust" (kremvax-test--json "undistrust-via"))
    (should (equal (kremvax-test--asking nil
                     (kremvax-test--messages (kremvax-distrust-author)))
                   '("You no longer mark Mara Lindqvist as someone you don't trust, and trust them through Guy Steele again")))
    (should (member "--json undistrust 84a9250039b1eab071d958f05b4c1547d64dd650e392c9eeb6bd9489c810f1d8"
                    (kremvax-test--calls)))
    (kremvax-test--reply "undistrust" (kremvax-test--json "undistrust"))
    (should (equal (kremvax-test--messages (kremvax-distrust-author))
                   '("You no longer mark Kaz Ito as someone you don't trust")))
    (kremvax-test--reply "undistrust" (kremvax-test--changed "undistrust"))
    (should (equal (kremvax-test--messages (kremvax-distrust-author))
                   '("You didn't mark Kaz Ito as someone you don't trust, so nothing changed")))))

(ert-deftest kremvax-test-trust-distrusted ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply
     "show" (string-replace "\"distrusted\":false,\"shares_trusted_name\":true"
                            "\"distrusted\":true,\"shares_trusted_name\":true"
                            (kremvax-test--json "show")))
    (kremvax-thread-show "fcf5629e")
    (set-buffer "*kremvax thread*")
    (kremvax-test--find "Guy Steele ✗ !")
    (kremvax-test--reply "trust" (kremvax-test--json "trust"))
    (should (equal (kremvax-test--messages (kremvax-trust-author))
                   '("You trust Kaz Ito, and no longer mark them as someone you don't trust; your trust list goes out with the next sync (g)")))))

(ert-deftest kremvax-test-mute-author ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "Kaz Ito · muted")
    (kremvax-test--reply "unmute-author" (kremvax-test--json "unmute-author"))
    (should (equal (kremvax-test--messages (kremvax-mute-author))
                   '("Unmuted Kaz Ito")))
    (should (equal (last (kremvax-test--calls) 2)
                   (list "--json unmute author a7f16cd67b71d780594e9956f3873978548906204bd0af2c97b58ea37dba4d78"
                         (concat "--json show " kremvax-test--thread-id))))
    (should (looking-at-p "Kaz Ito · muted"))
    (kremvax-test--reply "unmute-author" (kremvax-test--changed "unmute-author"))
    (should (equal (kremvax-test--messages (kremvax-mute-author))
                   '("Kaz Ito wasn't muted")))
    (kremvax-test--find "npub16gnqaf")
    (kremvax-test--reply "mute-author" (kremvax-test--json "mute-author"))
    (should (equal (kremvax-test--messages (kremvax-mute-author))
                   '("Muted Kaz Ito: their posts are hidden here; nothing was published")))
    (should (member "--json mute author 9a7a486e61299c974497ed119b57d7412d3867d8ce063499b9462de67ef2d52a"
                    (kremvax-test--calls)))
    (kremvax-test--reply "mute-author" (kremvax-test--changed "mute-author"))
    (should (equal (kremvax-test--messages (kremvax-mute-author))
                   '("Kaz Ito was already muted")))))

(ert-deftest kremvax-test-mute-folds-again ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "Kaz Ito · muted")
    (kremvax-thread-toggle)
    (should (looking-at-p "Kaz Ito · .* · muted: RET hides it$"))
    (kremvax-test--reply "show" (string-replace "\"muted\":true" "\"muted\":false"
                                                (kremvax-test--json "show")))
    (kremvax-test--reply "unmute-author" (kremvax-test--json "unmute-author"))
    (kremvax-mute-author)
    (should (looking-at-p "Kaz Ito · [-0-9: ]+$"))
    ;; Muted again, the post folds, though RET had shown it before.
    (kremvax-test--reply "show" (kremvax-test--json "show"))
    (kremvax-test--reply "mute-author" (kremvax-test--json "mute-author"))
    (kremvax-mute-author)
    (should (looking-at-p "Kaz Ito · muted: RET shows it$"))))

(ert-deftest kremvax-test-thread-fold-keys ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-collapse")
    (kremvax-test--find "(2 posts")
    (kremvax-thread-toggle)
    (should (equal kremvax--expanded
                   '((run . "9a7a486e61299c974497ed119b57d7412d3867d8ce063499b9462de67ef2d52a"))))
    ;; A run that starts with a post, and that post once muted, are
    ;; two folded lines with keys of their own.
    (setq kremvax--expanded
          '((run . "a7f16cd67b71d780594e9956f3873978548906204bd0af2c97b58ea37dba4d78")))
    (kremvax--thread-render)
    (kremvax-test--find "Kaz Ito")
    (should (looking-at-p "Kaz Ito · muted: RET shows it$"))
    (should (equal (get-text-property (point) 'kremvax-toggle)
                   '(muted . "a7f16cd67b71d780594e9956f3873978548906204bd0af2c97b58ea37dba4d78")))))

(ert-deftest kremvax-test-thread-quit-after-reading-on ()
  ;; q goes back to the thread being read, not the one opened first.
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads
     (kremvax-test--thread-list
      "comp.lang.lisp" (list kremvax-test--thread-id 0)
      '("d03c1b71f7077eda4bad83b661d7ed862bf4a1291a4cbc267368b5a03b42ea7f" 2)))
    (kremvax-test--reply "show" (kremvax-test--json "show"))
    (kremvax-test--reply
     "show-d03c1b71f7077eda4bad83b661d7ed862bf4a1291a4cbc267368b5a03b42ea7f"
     (kremvax-test--json "show-new"))
    (goto-char (kremvax--line-with 'kremvax-thread kremvax-test--thread-id))
    (set-window-point nil (point))
    (kremvax-threads-open)
    (with-current-buffer "*kremvax thread*"
      (kremvax-thread-next-unread-thread)
      (kremvax-thread-quit))
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))
    (should (string-prefix-p "d03c1b71" (save-excursion
                                          (goto-char (window-point))
                                          (get-text-property (point) 'kremvax-thread))))))

(ert-deftest kremvax-test-redraw-keeps-point-for-later ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (kremvax-threads-next)
    (should (equal (kremvax-test--thread-at-point) "Explaining the condition system to a Ja…"))
    (kremvax-test--reply "show" (kremvax-test--json "show"))
    (kremvax-threads-open)
    (with-current-buffer "*kremvax thread*"
      (kremvax-test--reply "mute-thread" (kremvax-test--json "mute-thread"))
      (kremvax-mute-thread)
      (kremvax-thread-quit))
    ;; The thread list was drawn again while the thread hid it, and
    ;; the window shows it again with point where it was.
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))
    (with-current-buffer "*kremvax: comp.lang.lisp*"
      (goto-char (window-point))
      (should (equal (kremvax-test--thread-at-point)
                     "Explaining the condition system to a Ja…")))))

(ert-deftest kremvax-test-trust-muted ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "Kaz Ito · muted")
    (kremvax-test--reply "trust" (kremvax-test--json "trust"))
    (should (equal (kremvax-test--messages (kremvax-trust-author))
                   '("You trust Kaz Ito; your trust list goes out with the next sync (g).  You muted them, so their posts stay hidden")))))

(ert-deftest kremvax-test-mute-thread ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (kremvax-test--find "bestnews368")
    (kremvax-test--reply "mute-thread" (kremvax-test--json "mute-thread"))
    (should (equal (kremvax-test--messages (kremvax-mute-thread))
                   '("Muted the thread \"LOOP or ITERATE?\"; nothing was published")))
    (should (equal (last (kremvax-test--calls) 2)
                   (list (concat "--json mute thread " kremvax-test--thread-id)
                         (concat "--json show " kremvax-test--thread-id))))
    (should (looking-at-p "bestnews368"))
    (kremvax-test--reply "mute-thread" (kremvax-test--changed "mute-thread"))
    (should (equal (kremvax-test--messages (kremvax-mute-thread))
                   '("The thread \"LOOP or ITERATE?\" was already muted")))))

(ert-deftest kremvax-test-unmute-thread ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "show" (string-replace "\"muted\":null,\"posts\""
                                                "\"muted\":\"thread\",\"posts\""
                                                (kremvax-test--json "show")))
    (kremvax-thread-show "fcf5629e")
    (set-buffer "*kremvax thread*")
    (should (string-suffix-p " · you muted this thread" (kremvax--thread-header)))
    (kremvax-test--reply "unmute-thread" (kremvax-test--json "unmute-thread"))
    (should (equal (kremvax-test--messages (kremvax-mute-thread))
                   '("Unmuted the thread \"LOOP or ITERATE?\"")))
    (should (member (concat "--json unmute thread " kremvax-test--thread-id)
                    (kremvax-test--calls)))
    (kremvax-test--reply "unmute-thread" (kremvax-test--changed "unmute-thread"))
    (should (equal (kremvax-test--messages (kremvax-mute-thread))
                   '("The thread \"LOOP or ITERATE?\" wasn't muted")))))

(ert-deftest kremvax-test-threads-trust ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (should (equal (kremvax-test--thread-at-point) "Macros vs. functions for DSLs"))
    (kremvax-test--reply "trust" (kremvax-test--json "trust-via"))
    (should (equal (kremvax-test--asking nil
                     (kremvax-test--messages (kremvax-trust-author)))
                   '("You trust Mara Lindqvist yourself now, not only through Guy Steele; your trust list goes out with the next sync (g)")))
    (should (equal (cddr (kremvax-test--calls))
                   '("--json trust ba239d493ed2b3dc8ca355583ceda007f1b8c3ac39732affc4eab813ab5951d6"
                     "--json threads comp.lang.lisp")))
    (should (equal (kremvax-test--thread-at-point) "Macros vs. functions for DSLs"))
    (kremvax-threads-next)
    (should (equal (kremvax-test--thread-at-point) "Explaining the condition system to a Ja…"))
    (kremvax-test--asking (list nil)
      (kremvax-trust-author))
    (should (equal kremvax-test--questions
                   '("Stop trusting Guy Steele (npub1cky0ha…u7gk)? ")))
    (goto-char (point-min))
    (let ((err (should-error (kremvax-trust-author) :type 'user-error)))
      (should (equal (cadr err) "No thread on this line")))
    (search-forward "── 5 threads")
    (should-error (kremvax-mute-thread) :type 'user-error)))

(ert-deftest kremvax-test-threads-mute ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (search-forward "── 1 thread you muted")
    (kremvax-threads-open)
    (kremvax-threads-next)
    (should (equal (kremvax-test--thread-at-point) "LOOP or ITERATE?"))
    (kremvax-test--reply "unmute-thread" (kremvax-test--json "unmute-thread"))
    (should (equal (kremvax-test--messages (kremvax-mute-thread))
                   '("Unmuted the thread \"LOOP or ITERATE?\"")))
    (should (equal (last (kremvax-test--calls) 2)
                   '("--json unmute thread 6bfdd52fa9cb8f8c2777e4a072723cf28b21157b4e0c864ba67a205e880e3773"
                     "--json threads comp.lang.lisp")))
    ;; The thread is muted, so only `kremvax muted' says whether its
    ;; author is muted too.
    (kremvax-test--reply "muted" (kremvax-test--json "muted"))
    (kremvax-test--reply "mute-author" (kremvax-test--json "mute-author"))
    (kremvax-mute-author)
    (should (equal (last (kremvax-test--calls) 3)
                   '("--json muted"
                     "--json mute author 6bfdd52fa9cb8f8c2777e4a072723cf28b21157b4e0c864ba67a205e880e3773"
                     "--json threads comp.lang.lisp")))
    (kremvax-test--reply "muted" (string-replace
                                  "c69a356f63bddbf6b789f3167e962c21655ae7bae1ebff4c43554eb62e37285f"
                                  "4e57d0cb5da760c1ffa234eba474e7baa388e53a4a755589f175f6ae8a2fc76d"
                                  (kremvax-test--json "muted")))
    (kremvax-test--reply "unmute-author" (kremvax-test--json "unmute-author"))
    (kremvax-mute-author)
    (should (equal (last (kremvax-test--calls) 3)
                   '("--json muted"
                     "--json unmute author 6bfdd52fa9cb8f8c2777e4a072723cf28b21157b4e0c864ba67a205e880e3773"
                     "--json threads comp.lang.lisp")))))

(ert-deftest kremvax-test-threads-muted-author ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads (string-replace "\"muted\":null" "\"muted\":\"author\""
                                                (kremvax-test--threads-json t 1)))
    (search-forward "── 1 thread you muted")
    (kremvax-threads-open)
    (kremvax-threads-next)
    (should (string-suffix-p "(you muted its author)"
                             (buffer-substring (line-beginning-position) (line-end-position))))
    (kremvax-test--reply "unmute-author" (kremvax-test--json "unmute-author"))
    (kremvax-test--reply "mute-thread" (kremvax-test--json "mute-thread"))
    (kremvax-mute-author)
    (kremvax-mute-thread)
    (should (equal (seq-remove (lambda (call) (string-prefix-p "--json threads" call))
                               (cddr (kremvax-test--calls)))
                   (list (concat "--json unmute author " (make-string 63 ?0) "1")
                         (concat "--json mute thread " (make-string 63 ?0) "1"))))))

;;;; Replies to you
;;
;; Recorded as alice, who follows no groups.  replies.json lists six,
;; the newest first: Rex, nooga and Mara Lindqvist in alice's thread in
;; test.kremvax, two mentions, and nooga's answer to alice's reply in
;; comp.lang.lisp.  replies-after.json is the list after reading alice's
;; thread, show-answers.json.  replies-collapse.json is the list with
;; strangers collapsed and Rex muted.  show-mentioned.json is a thread
;; whose last post mentions alice, and show-mentioned-scanned.json the
;; same thread after a scan brought the answer to that post.

(defconst kremvax-test--rex-reply
  "dbc2385864a46458e47b7853b095441b3f6ca2767544743cbcaed5a356935e7e"
  "The id of Rex's reply in alice's thread.")

(defconst kremvax-test--nooga-reply
  "ee0146f75b1ba2db6f1cd413897abda5b8b5277ebeb76145924bb3d93b64414d"
  "The id of nooga's reply to Mara Lindqvist in alice's thread.")

(defconst kremvax-test--answered-thread
  "782d2c08da40d8f7e5519449ab61fc6cf4fd30fce0a0a4765f81ce3edad05198"
  "The id of alice's thread.")

(defconst kremvax-test--mention-alone
  "eae33b6b52ddeb1a175a006622632897631825c5cdc49ce3c8d3f2227353e9be"
  "The id of Don Knuth's mention, the first post of its thread.")

(defconst kremvax-test--mention-below
  "a7c83cd0a8dfb56e8049083ff2ed1bd7752adbc24eee9ce2bcae36786e5678f5"
  "The id of nooga's mention, a reply in Mara Lindqvist's thread.")

(defconst kremvax-test--lisp-reply
  "4a1c8eb0ece71fef7f04593617dd5170ef5d6148fa0a256929f6fbcbb99768be"
  "The id of nooga's answer to alice's reply.")

(defconst kremvax-test--no-groups "{\"mode\":\"everyone\",\"groups\":[]}"
  "What `kremvax groups' prints when you follow none.")

(defun kremvax-test--start-replies (&optional json)
  "Start with no groups and the replies recorded as JSON, or replies.json."
  (kremvax-test--start)
  (kremvax-test--reply "groups" kremvax-test--no-groups)
  (kremvax-test--reply "replies" (kremvax-test--json (or json "replies")))
  (kremvax-test--reply (concat "show-" kremvax-test--nooga-reply)
                       (kremvax-test--json "show-answers"))
  (kremvax-test--reply (concat "show-" kremvax-test--rex-reply)
                       (kremvax-test--json "show-answers"))
  (kremvax-test--reply (concat "show-" kremvax-test--mention-below)
                       (kremvax-test--json "show-mentioned"))
  (kremvax))

(defun kremvax-test--reply-at-point ()
  "The id of the reply on this line."
  (get-text-property (line-beginning-position) 'kremvax-reply))

(ert-deftest kremvax-test-groups-replies ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (should (equal (kremvax-test--calls t)
                   '("--json version" "--json profile" "--json groups" "--json replies"
                     "--json likes --peek")))
    (with-current-buffer "*kremvax*"
      (should (equal (buffer-string)
                     (concat
                      "      6  Replies to you    4 threads\n"
                      "         Likes               0 posts\n\n"
                      "You follow no groups yet.  U subscribes to one, such as nostr.apps.kremvax,\n"
                      "and B browses the groups on your relays.  Replies to you and likes of\n"
                      "your posts arrive either way.\n")))
      ;; Point starts there when something is unread, and RET opens it.
      (should (bobp))
      (should (eq (get-text-property (+ (point) 9) 'face) 'kremvax-unread))
      (should-error (call-interactively #'kremvax-unsubscribe) :type 'user-error)
      (kremvax-groups-open))
    (should (eq (window-buffer) (get-buffer "*kremvax replies*")))))

(ert-deftest kremvax-test-groups-replies-and-groups ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "replies" (kremvax-test--json "replies-collapse"))
    (kremvax)
    (with-current-buffer "*kremvax*"
      (should (string-prefix-p
               (concat "      4  Replies to you    3 threads  1 post hidden\n"
                       "         Likes               0 posts\n\n"
                       "      2  comp.lang.lisp    4 threads  64 posts hidden\n")
               (buffer-string)))
      (should (bobp))
      (kremvax-groups-next-unread)
      (should (equal (kremvax--group-at-point) "comp.lang.lisp"))
      (kremvax-groups-previous-unread)
      (should (bobp))
      (should (eq (keymap-lookup (current-local-map) "R") #'kremvax-replies)))))

(ert-deftest kremvax-test-groups-start ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply
     "groups"
     (concat "{\"mode\":\"everyone\",\"groups\":["
             "{\"group\":\"a.one\",\"threads\":1,\"posts\":1,\"unread\":0,\"hidden_threads\":0,\"hidden_posts\":0},"
             "{\"group\":\"b.two\",\"threads\":1,\"posts\":3,\"unread\":0,\"hidden_threads\":0,\"hidden_posts\":0}]}"))
    (kremvax)
    ;; With nothing unread, it is the first group, and not Replies to you.
    (with-current-buffer "*kremvax*"
      (should (equal (kremvax--group-at-point) "a.one"))
      (forward-line 1))
    ;; Coming back keeps the place.
    (kremvax)
    (with-current-buffer "*kremvax*"
      (should (equal (kremvax--group-at-point) "b.two")))))

(ert-deftest kremvax-test-replies ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-replies)
    (should (equal (car (last (kremvax-test--calls t))) "--json replies"))
    (with-current-buffer "*kremvax replies*"
      (should (derived-mode-p 'kremvax-replies-mode))
      (should (equal (kremvax--replies-header)
                     " Replies to you · People you don't know: shown"))
      (should (equal (kremvax-test--reply-at-point) kremvax-test--rex-reply))
      (let ((lines (kremvax-test--lines)))
        (should (= (length lines) 7))
        (should (string-match-p "^   From +Subject +Group +Age$" (nth 0 lines)))
        (should (string-match-p
                 "^ ● Rex +Who remembers their first terminal\\?   test\\.kremvax  +[0-9a-zA-Z ]+$"
                 (nth 1 lines)))
        (should (string-match-p
                 "^ ● Don Knuth +A question about VT220s +alt\\.folklore\\.computers +[0-9a-z]+ +mentions you$"
                 (nth 2 lines)))
        (should (string-match-p "^ ● nooga ✓ +Tabs or spaces\\? .* mentions you$" (nth 3 lines)))
        (should (string-match-p "^ ● Mara Lindqvist ✓ via nooga +Who remembers" (nth 5 lines)))
        (should (string-match-p "^ ● nooga ✓ +Macros or functions\\? +comp\\.lang\\.lisp"
                                (nth 6 lines)))
        ;; The columns line up.
        (should (= 1 (length (delete-dups
                              (mapcar (lambda (line)
                                        (string-width (substring line 0 (string-match "\\(test\\|alt\\|comp\\)\\." line))))
                                      (cdr lines)))))))
      (should-not (string-match-p "left out" (buffer-string))))))

(ert-deftest kremvax-test-replies-left-out ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies "replies-collapse")
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (should (equal (last (kremvax-test--lines) 2)
                     '(" ── 1 post from people you don't know left out: / changes that"
                       " ── 1 post from people or in threads you muted left out")))
      (should-not (string-match-p "Rex\\|Don Knuth" (buffer-string))))
    ;; With nothing else to list, only the counts show.
    (kremvax-test--reply
     "replies" "{\"mode\":\"trusted\",\"replies\":[],\"muted_replies\":0,\"hidden_replies\":950}")
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (should (equal (buffer-string)
                     " ── 950 posts from people you don't know left out: / changes that\n")))))

(ert-deftest kremvax-test-replies-apostrophes ()
  ;; `substitute-command-keys' would curl them, as in the help.
  (kremvax-test--with-stand-in
    (let ((text-quoting-style 'curve))
      (kremvax-test--start-replies "replies-collapse")
      (kremvax-replies)
      (kremvax-test--reply "threads" (kremvax-test--json "threads-looked-into"))
      (kremvax-threads "test.kremvax")
      (kremvax-thread-show kremvax-test--mention-below 'replies)
      (kremvax-test--reply "likes" (kremvax-test--json "likes-collapse"))
      (kremvax-likes)
      (dolist (name '("*kremvax*" "*kremvax replies*" "*kremvax: test.kremvax*"
                      "*kremvax thread*" "*kremvax likes*"))
        (with-current-buffer name
          (should-not (string-match-p "’" (buffer-string)))
          (unless (equal name "*kremvax*")
            (should (string-match-p "don't" (buffer-string)))))))))

(ert-deftest kremvax-test-replies-empty ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (should (string-prefix-p "\nNo replies to you yet.  When someone answers" (buffer-string)))
      (should-error (kremvax-replies-open) :type 'user-error)
      (should-error (kremvax-trust-author) :type 'user-error))))

(ert-deftest kremvax-test-replies-text ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-test--reply
     "replies"
     (string-replace
      "Macros or functions?"
      "Terminals I still miss\\u001b[31m\\u202e (was: Who remembers their first terminal?)"
      (kremvax-test--json "replies")))
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (should (string-match-p "nooga ✓ +Terminals I still miss\\[31m (was: Wh…  comp\\.lang\\.lisp"
                              (buffer-string))))))

(ert-deftest kremvax-test-replies-error ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "replies" (kremvax-test--json "not-initialized") 1)
    (should-error (kremvax-replies) :type 'user-error)
    (should-not (get-buffer "*kremvax replies*"))))

(ert-deftest kremvax-test-replies-moving ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies "replies-after")
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      ;; It opens on the first unread one, below Rex's.
      (should (equal (kremvax-test--reply-at-point) kremvax-test--mention-alone))
      (kremvax-replies-next-unread)
      (should (equal (kremvax-test--reply-at-point) kremvax-test--mention-below))
      (kremvax-replies-next-unread)
      (should (equal (kremvax-test--reply-at-point) kremvax-test--lisp-reply))
      (should (equal (kremvax-test--messages (kremvax-replies-next-unread)
                                             (kremvax-replies-next))
                     '("No more unread replies" "No more replies")))
      (kremvax-replies-previous)
      (kremvax-replies-previous)
      (should (equal (kremvax-test--reply-at-point) kremvax-test--nooga-reply))
      (kremvax-replies-previous-unread)
      (kremvax-replies-previous-unread)
      (should (equal (kremvax-test--messages (kremvax-replies-previous-unread))
                     '("No earlier unread replies")))
      (kremvax-replies-previous)
      (should (equal (kremvax-test--reply-at-point) kremvax-test--rex-reply))
      (should (equal (kremvax-test--messages (kremvax-replies-previous))
                     '("No earlier replies"))))))

(ert-deftest kremvax-test-replies-open-and-quit ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (goto-char (kremvax--line-with 'kremvax-reply kremvax-test--nooga-reply))
      (set-window-point nil (point))
      (kremvax-test--reply "replies" (kremvax-test--json "replies-after"))
      (kremvax-replies-open))
    (should (member (concat "--json show " kremvax-test--nooga-reply) (kremvax-test--calls)))
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (with-current-buffer "*kremvax thread*"
      ;; On the reply, and not on Mara's, the first new post.
      (should (equal (kremvax-test--post-id) kremvax-test--nooga-reply))
      (should (looking-at-p "nooga ✓ .* · new$"))
      (should (equal kremvax--thread-id kremvax-test--answered-thread))
      (kremvax-thread-previous-new)
      (should (looking-at-p "Mara Lindqvist ✓ via nooga .* · new$"))
      (kremvax-thread-quit))
    ;; Back on the same reply, and the whole thread is read.
    (should (eq (window-buffer) (get-buffer "*kremvax replies*")))
    (with-current-buffer "*kremvax replies*"
      (should (equal (kremvax-test--reply-at-point) kremvax-test--nooga-reply))
      (should (equal (mapcar (lambda (line) (substring line 1 2)) (cdr (kremvax-test--lines)))
                     '(" " "●" "●" " " " " "●")))
      (kremvax-replies-quit))
    (should-not (get-buffer "*kremvax replies*"))
    (should (eq (window-buffer) (get-buffer "*kremvax*")))
    (with-current-buffer "*kremvax*"
      (should (string-prefix-p "      3  Replies to you    4 threads\n" (buffer-string))))))

(ert-deftest kremvax-test-replies-open-folded ()
  ;; A reply that isn't drawn, however that came about: the first new post.
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-test--reply "show" (kremvax-test--json "show-answers"))
    (kremvax-thread-show "not-there" 'replies)
    (with-current-buffer "*kremvax thread*"
      (should (looking-at-p "Mara Lindqvist")))))

(ert-deftest kremvax-test-replies-read-on ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-replies)
    (kremvax-test--reply "replies" (kremvax-test--json "replies-after"))
    (kremvax-test--reply (concat "show-" kremvax-test--lisp-reply)
                         (kremvax-test--json "show-answers"))
    (with-current-buffer "*kremvax replies*"
      (goto-char (kremvax--line-with 'kremvax-reply kremvax-test--nooga-reply))
      (kremvax-replies-open))
    (let ((shown (lambda ()
                   (substring (car (last (seq-filter
                                          (lambda (call) (string-prefix-p "--json show" call))
                                          (kremvax-test--calls))))
                              12))))
      (with-current-buffer "*kremvax thread*"
        ;; Down the list first, past the replies already read.
        (kremvax-thread-next-unread-thread)
        (should (equal (funcall shown) kremvax-test--lisp-reply))
        (should (equal kremvax--reply kremvax-test--lisp-reply)))
      ;; The one left is above, and it is in a thread of its own.
      (let ((left (json-parse-string (kremvax-test--json "replies-after")
                                     :object-type 'alist :null-object nil :false-object nil)))
        (seq-doseq (reply (alist-get 'replies left))
          (unless (equal (alist-get 'id reply) kremvax-test--mention-below)
            (setf (alist-get 'unread reply) nil)))
        (should (equal (kremvax--next-unread-reply left kremvax-test--lisp-reply "x")
                       kremvax-test--mention-below))
        (should-not (kremvax--next-unread-reply
                     left kremvax-test--lisp-reply
                     (alist-get 'thread (seq-find (lambda (reply) (alist-get 'unread reply))
                                                  (alist-get 'replies left)))))))
    ;; The list shows where you are.
    (with-current-buffer "*kremvax replies*"
      (should (equal (kremvax-test--reply-at-point) kremvax-test--lisp-reply)))))

(ert-deftest kremvax-test-replies-then-groups ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (kremvax-replies-open))
    ;; No reply is unread, and two groups have unread posts.
    (kremvax-test--reply "replies" (string-replace "\"unread\":true" "\"unread\":false"
                                                   (kremvax-test--json "replies")))
    (kremvax-test--reply "groups" (kremvax-test--json "groups"))
    (kremvax-test--reply "threads" (kremvax-test--thread-list "comp.lang.lisp" '("one" 1)))
    (kremvax-test--reply "show-one" (kremvax-test--json "show-new"))
    (with-current-buffer "*kremvax thread*"
      (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                     '("No more unread replies to you; SPC goes on to comp.lang.lisp")))
      (kremvax-thread-next-unread-thread))
    (should-not (get-buffer "*kremvax replies*"))
    (should (get-buffer "*kremvax: comp.lang.lisp*"))
    (with-current-buffer "*kremvax thread*"
      (should-not kremvax--reply)
      (kremvax-thread-quit))
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))))

(ert-deftest kremvax-test-groups-then-replies ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-test--reply "threads" (kremvax-test--thread-list "comp.lang.lisp"))
    (kremvax-test--reply "groups" (kremvax-test--json "groups"))
    (kremvax-test--open-thread "show-new")
    ;; test.kremvax comes after comp.lang.lisp, and the replies after it.
    (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                   '("No more unread threads in comp.lang.lisp; SPC goes on to test.kremvax")))
    (setq kremvax--next-group nil)
    (kremvax-test--reply "groups" (string-replace "\"unread\":6" "\"unread\":0"
                                                  (kremvax-test--json "groups")))
    (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                   '("No more unread threads in comp.lang.lisp; SPC goes on to the replies to you")))
    (kremvax-thread-next-unread-thread)
    (should (get-buffer "*kremvax replies*"))
    (with-current-buffer "*kremvax thread*"
      (should (equal kremvax--reply kremvax-test--rex-reply))
      (should (equal (kremvax-test--post-id) kremvax-test--rex-reply)))))

(ert-deftest kremvax-test-replies-no-more ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (kremvax-replies-open))
    (kremvax-test--reply "replies" (string-replace "\"unread\":true" "\"unread\":false"
                                                   (kremvax-test--json "replies")))
    (with-current-buffer "*kremvax thread*"
      (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                     '("No more unread posts"))))))

(ert-deftest kremvax-test-replies-trust-and-mute ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-replies)
    (set-buffer "*kremvax replies*")
    (dolist (key '(("t" . kremvax-trust-author) ("x" . kremvax-distrust-author)
                   ("m" . kremvax-mute-author) ("M" . kremvax-mute-thread)))
      (should (eq (keymap-lookup kremvax-replies-mode-map (car key)) (cdr key))))
    ;; Rex's reply is on this line, and once muted it isn't listed.
    (kremvax-test--reply "mute-author" (kremvax-test--json "mute-rex"))
    (kremvax-test--reply "replies" (kremvax-test--json "replies-collapse"))
    (should (equal (kremvax-test--messages (kremvax-mute-author))
                   '("Muted Rex: their posts are hidden here; nothing was published")))
    (should (member (concat "--json mute author " kremvax-test--rex-reply)
                    (kremvax-test--calls)))
    (should-not (kremvax--line-with 'kremvax-reply kremvax-test--rex-reply))
    ;; The thread is the reply's, and not the reply itself.
    (goto-char (kremvax--line-with 'kremvax-reply kremvax-test--nooga-reply))
    (kremvax-test--reply "mute-thread" (kremvax-test--json "mute-thread"))
    (kremvax-mute-thread)
    (should (member (concat "--json mute thread " kremvax-test--answered-thread)
                    (kremvax-test--calls)))
    ;; Someone you trust yourself: it asks first.
    (kremvax-test--asking (list nil)
      (kremvax-trust-author))
    (should (string-prefix-p "Stop trusting nooga (npub1" (car kremvax-test--questions)))))

(ert-deftest kremvax-test-replies-redraw-with-the-others ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies "replies-collapse")
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (goto-char (kremvax--line-with 'kremvax-reply kremvax-test--lisp-reply)))
    (kremvax-test--reply "replies" (kremvax-test--json "replies"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-replies"))
    (should (equal (car (last (kremvax-test--messages
                                (kremvax-sync)
                                (kremvax-test--wait-for-sync))))
                   "Synced: 6 new posts.  4 new replies to you and 2 new mentions of you.  You follow no groups, so only replies to you and likes of your posts were fetched"))
    ;; Two came in above, and point is still on the same reply.
    (with-current-buffer "*kremvax replies*"
      (should (= (length (kremvax-test--lines)) 7))
      (should (equal (kremvax-test--reply-at-point) kremvax-test--lisp-reply)))))

;;;; Likes of your posts
;;
;; likes.json is what `kremvax likes' gave alice: four of her posts that
;; people like, three of them with new likes, one in each group.  Mara
;; Lindqvist is new on the first, along with someone with no profile, and
;; Bill Joy on the second, which three others liked before.  The third is
;; liked by Dan Ingalls and by someone else called nooga, both new.
;; likes-seen.json is the list after that, with nothing new.  In
;; likes-arrived.json Don Knuth has liked the fourth post since, and in
;; likes-taken-back.json Bill Joy has also taken his like back.
;; likes-collapse.json is the list with strangers collapsed and the other
;; nooga muted, and likes-flood.json the list after 2,500 new keys liked
;; the second post.  sync-likes.json is the sync that brought the first,
;; and show-hum.json the thread of the first post.

(defconst kremvax-test--hum
  "470788830a69c47011a731f13a2d1186583163746dbad80052d9bc58018c7c80"
  "The id of alice's reply about VT220s, first in likes.json.")

(defconst kremvax-test--amber
  "7757680037fcf134922ffc74ff63206a70d62965a56690e62bab4ce7223ce875"
  "The id of alice's reply about her first terminal.")

(defconst kremvax-test--tabs
  "64f5fc467e14449717fe31bd053ea2fb606260d204ea77a2f3e1834123ac1dc7"
  "The id of the thread alice started about tabs.")

(defconst kremvax-test--macros
  "7a7d8179ef98d1b3da9352b70e1243e6623390d7a8ddc8f6291579545075cafa"
  "The id of the thread alice started about macros, last in likes.json.")

(defun kremvax-test--start-likes (&optional json)
  "Start with the likes recorded as JSON, or likes.json, which are new.
Once the list has been opened, nothing is new."
  (kremvax-test--start)
  (kremvax-test--reply "likes---peek.once" (kremvax-test--json (or json "likes")))
  (kremvax-test--reply "likes---peek" (kremvax-test--json "likes-seen"))
  (kremvax-test--reply "likes" (kremvax-test--json (or json "likes")))
  (kremvax-test--reply "show" (kremvax-test--json "show-hum"))
  (kremvax))

(defun kremvax-test--liked-post-at-point ()
  "The id of the liked post on this line."
  (get-text-property (line-beginning-position) 'kremvax-liked-post))

(defun kremvax-test--dots ()
  "Whether each post in Likes has a dot, as a list."
  (with-current-buffer "*kremvax likes*"
    (mapcar (lambda (line) (string-prefix-p " ●" line))
            (seq-filter (lambda (line) (string-match-p "^ [● ] [^ ─]" line))
                        (cdr (kremvax-test--lines))))))

(defun kremvax-test--likes-line ()
  "The line for Likes in the groups buffer."
  (with-current-buffer "*kremvax*"
    (nth 1 (kremvax-test--lines))))

(defun kremvax-test--settled-p ()
  "Whether Kremvax was told, by `likes' without --peek, that likes were seen."
  (member "--json likes" (kremvax-test--calls)))

(ert-deftest kremvax-test-groups-likes ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    ;; Only looking: the likes stay new.
    (should (equal (kremvax-test--calls t)
                   '("--json version" "--json profile" "--json groups" "--json replies"
                     "--json likes --peek")))
    (with-current-buffer "*kremvax*"
      (should (string-prefix-p
               (concat "         Replies to you    0 threads\n"
                       "      3  Likes               4 posts\n\n"
                       "      2  comp.lang.lisp    4 threads  64 posts hidden\n")
               (buffer-string)))
      ;; Quieter than unread posts, and `n' passes it by.
      (kremvax-test--find "Likes")
      (should (eq (get-text-property (+ (point) 6) 'face) 'kremvax-hidden))
      (should-not (get-text-property (+ (point) 9) 'face))
      (goto-char (point-min))
      (kremvax-groups-next-unread)
      (should (equal (kremvax--group-at-point) "comp.lang.lisp"))
      (should (equal (kremvax-test--messages (kremvax-groups-previous-unread))
                     '("No earlier groups with unread posts")))
      ;; RET there opens it, and a redraw keeps point there.
      (kremvax-test--find "Likes")
      (revert-buffer)
      (should (looking-at-p " +Likes"))
      (should-error (call-interactively #'kremvax-unsubscribe) :type 'user-error)
      (kremvax-groups-open))
    (should (eq (window-buffer) (get-buffer "*kremvax likes*")))))

(ert-deftest kremvax-test-likes ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (should (kremvax-test--settled-p))
    ;; The number goes at once.
    (should (equal (kremvax-test--likes-line) "         Likes               4 posts"))
    (with-current-buffer "*kremvax likes*"
      (should (derived-mode-p 'kremvax-likes-mode))
      (should (equal (kremvax--likes-header)
                     " Likes of your posts · People you don't know: shown"))
      (should (equal (kremvax-test--liked-post-at-point) kremvax-test--hum))
      (let ((lines (kremvax-test--lines)))
        (should (= (length lines) 5))
        (should (string-match-p "^   Liked by +Your post +Group +Age$" (nth 0 lines)))
        ;; A reply shows its first words, and a thread its subject.
        (should (string-match-p
                 "^ ● Mara Lindqvist ✓ and 1 other  +It hummed in B flat\\. +alt\\.folklore\\.computers  [0-9a-zA-Z ]+$"
                 (nth 1 lines)))
        ;; The person whose like is new comes before those you trust.
        (should (string-match-p
                 "^ ● Bill Joy and 3 others  +A VT220, amber, borrowed from work …  test\\.kremvax "
                 (nth 2 lines)))
        (should (string-match-p
                 "^ ● nooga ! and Dan Ingalls  +Tabs or spaces, 1978 edition +comp\\.editors "
                 (nth 3 lines)))
        (should (string-match-p
                 "^   Mara Lindqvist ✓ and Bill Joy  +Macros or functions\\? +comp\\.lang\\.lisp "
                 (nth 4 lines)))
        ;; The columns line up.
        (should (= 1 (length (delete-dups
                              (mapcar (lambda (line)
                                        (string-width
                                         (substring line 0 (string-match "\\(test\\|alt\\|comp\\)\\.[a-z.]+  " line))))
                                      (cdr lines)))))))
      (should-not (string-match-p "not counted" (buffer-string)))
      ;; Bold only where there are new likes, and the marks keep their colours.
      (kremvax-test--find "Mara Lindqvist ✓ and 1 other")
      (should (memq 'kremvax-unread (ensure-list (get-text-property (+ (point) 3) 'face))))
      (search-forward "✓")
      (should (equal (get-text-property (1- (point)) 'face) '(kremvax-trusted kremvax-unread)))
      (should (equal (substring-no-properties (get-text-property (1- (point)) 'help-echo))
                     "Mara Lindqvist ✓ and 1 other like this"))
      (kremvax-test--find "Macros")
      (should-not (get-text-property (+ (point) 3) 'face)))))

(ert-deftest kremvax-test-likes-keep-their-dots ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (let ((before (with-current-buffer "*kremvax likes*" (buffer-string))))
      ;; Kremvax says that nothing is new now.
      (kremvax--refresh-all)
      (with-current-buffer "*kremvax likes*"
        (should (equal (replace-regexp-in-string "  [^ ]+ *$" "" (buffer-string))
                       (replace-regexp-in-string "  [^ ]+ *$" "" before)))))
    (should (equal (kremvax-test--dots) '(t t t nil)))
    ;; Until you open it again.
    (kremvax-test--reply "likes" (kremvax-test--json "likes-seen"))
    (kremvax-likes)
    (should (equal (kremvax-test--dots) '(nil nil nil nil)))
    (with-current-buffer "*kremvax likes*"
      (should (equal (kremvax-test--liked-post-at-point) kremvax-test--hum))
      (should (string-match-p "^   nooga ✓ and 3 others " (buffer-string))))))

(ert-deftest kremvax-test-likes-arrive ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (delete-file (expand-file-name "calls" kremvax-test--dir))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-likes"))
    (kremvax-test--reply "likes---peek" (kremvax-test--json "likes-arrived"))
    (with-current-buffer "*kremvax likes*"
      (goto-char (kremvax--line-with 'kremvax-liked-post kremvax-test--tabs))
      (set-window-point nil (point)))
    (kremvax-sync)
    (kremvax-test--wait-for-sync)
    ;; It is marked, and still new, and point stays.
    (should-not (kremvax-test--settled-p))
    (should (equal (kremvax-test--dots) '(t t t t)))
    (should (equal (kremvax-test--likes-line) "      1  Likes               4 posts"))
    (with-current-buffer "*kremvax likes*"
      (should (string-match-p "^ ● Don Knuth and 2 others +Macros or functions" (nth 1 (kremvax-test--lines))))
      (should (equal (kremvax-test--liked-post-at-point) kremvax-test--tabs))
      ;; Leaving the list settles it.
      (kremvax-test--reply "likes---peek.once" (kremvax-test--json "likes-arrived"))
      (kremvax-test--reply "likes---peek" (kremvax-test--json "likes-seen"))
      (kremvax-likes-quit))
    (should (kremvax-test--settled-p))
    (should-not (get-buffer "*kremvax likes*"))
    (should (eq (window-buffer) (get-buffer "*kremvax*")))
    (should (equal (kremvax-test--likes-line) "         Likes               4 posts"))))

(ert-deftest kremvax-test-likes-quit-leaves-others-new ()
  ;; The graphical client brought a like since the list was drawn.
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (kremvax--refresh-all)
    (delete-file (expand-file-name "calls" kremvax-test--dir))
    (kremvax-test--reply "likes---peek" (kremvax-test--json "likes-arrived"))
    (with-current-buffer "*kremvax likes*"
      (kremvax-likes-quit))
    (should-not (kremvax-test--settled-p))
    (should-not (get-buffer "*kremvax likes*"))))

(ert-deftest kremvax-test-likes-quit-at-once ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (let ((calls (kremvax-test--calls t)))
      (with-current-buffer "*kremvax likes*"
        (kremvax-likes-quit))
      ;; Opening it settled everything.
      (should (equal (kremvax-test--calls t) calls)))
    (should (eq (window-buffer) (get-buffer "*kremvax*")))
    ;; An error doesn't keep it open.
    (kremvax-likes)
    (kremvax--refresh-all)
    (kremvax-test--reply "likes---peek" (kremvax-test--json "not-initialized") 1)
    (with-current-buffer "*kremvax likes*"
      (should (= 1 (length (kremvax-test--messages (kremvax-likes-quit))))))
    (should-not (get-buffer "*kremvax likes*"))))

(ert-deftest kremvax-test-likes-taken-back ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (kremvax-test--reply "likes---peek" (kremvax-test--json "likes-taken-back"))
    (kremvax--refresh-all)
    ;; Bill Joy's was the only new one on that post, now last.
    (should (equal (kremvax-test--dots) '(t t t nil)))
    (with-current-buffer "*kremvax likes*"
      (should (string-match-p "^   nooga ✓ and 2 others +A VT220"
                              (car (last (kremvax-test--lines))))))))

(ert-deftest kremvax-test-likes-left-out ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes "likes-collapse")
    (should (equal (kremvax-test--likes-line) "         Likes               3 posts"))
    (kremvax-likes)
    (with-current-buffer "*kremvax likes*"
      (should (equal (last (kremvax-test--lines) 2)
                     '(" ── 6 likes from people you don't know not counted: / changes that"
                       " ── 1 like from people or in threads you muted not counted")))
      (should-not (string-match-p "Bill Joy\\|Tabs" (buffer-string)))
      (should (string-match-p "^   nooga ✓  +A VT220" (buffer-string)))
      (goto-char (kremvax--line-with 'kremvax-liked-post kremvax-test--amber))
      (should (equal (kremvax-test--who-likes)
                     "nooga ✓ likes this.  Not counted: 2 from people you don't know")))
    ;; With nothing else to list, only the counts show.
    (kremvax-test--reply
     "likes" "{\"mode\":\"trusted\",\"posts\":[],\"muted_likes\":0,\"hidden_likes\":950}")
    (kremvax-likes)
    (with-current-buffer "*kremvax likes*"
      (should (equal (buffer-string)
                     " ── 950 likes from people you don't know not counted: / changes that\n")))))

(ert-deftest kremvax-test-likes-strangers-shown-again ()
  ;; A dot goes with the people who were new, and comes back with them.
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (kremvax-test--reply "likes---peek" (kremvax-test--json "likes-collapse"))
    (kremvax--refresh-all)
    (should (equal (kremvax-test--dots) '(t nil nil)))
    (kremvax-test--reply "likes---peek" (kremvax-test--json "likes-seen"))
    (kremvax--refresh-all)
    (should (equal (kremvax-test--dots) '(t t t nil)))))

(ert-deftest kremvax-test-likes-flood ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes "likes-flood")
    ;; One post, however many people like it.
    (should (equal (kremvax-test--likes-line) "      1  Likes               4 posts"))
    (kremvax-likes)
    (with-current-buffer "*kremvax likes*"
      (should (string-match-p "^ ● nooga ✓ and 2002 others +A VT220" (nth 1 (kremvax-test--lines)))))
    ;; Kremvax names only ten of them, so the dot stays after a redraw.
    (kremvax-test--reply "likes---peek"
                         (string-replace "\"new\":2000" "\"new\":0" (kremvax-test--json "likes-flood")))
    (kremvax--refresh-all)
    (should (equal (kremvax-test--dots) '(t nil nil nil)))))

(ert-deftest kremvax-test-likes-empty ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (should (equal (kremvax-test--likes-line) "         Likes               0 posts"))
    (kremvax-likes)
    (with-current-buffer "*kremvax likes*"
      (should (string-prefix-p "\nNo likes yet.  When someone likes one of your posts" (buffer-string)))
      (dolist (command '(kremvax-likes-open kremvax-who-likes kremvax-trust-author
                                            kremvax-mute-author kremvax-mute-thread))
        (should-error (call-interactively command) :type 'user-error)))))

(ert-deftest kremvax-test-likes-error ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "likes" (kremvax-test--json "not-initialized") 1)
    (should-error (kremvax-likes) :type 'user-error)
    (should-not (get-buffer "*kremvax likes*"))))

(defun kremvax-test--liker (name &rest more)
  "A person called NAME, with MORE fields, or with only a key if nil."
  `((name . ,(or name "npub1f99hdq…24q8"))
    (npub . "npub1f99hdq58hn74huaxa6kzp2a4sfx4ttrz7j8as6g2uulthaza6ptsaf24q8")
    (pubkey . ,(format "key of %s" name))
    ,@more))

(ert-deftest kremvax-test-likers-cell ()
  (let ((cell (lambda (count &rest people)
                (let ((text (kremvax--likers-cell
                             `((id . "1") (likes (count . ,count) (people . ,(vconcat people)))))))
                  (should (<= (string-width text) kremvax--likers-width))
                  (substring-no-properties text))))
        (nooga (kremvax-test--liker "nooga" '(trusted . t)))
        (long "Someone With Quite a Long Name of Their Own"))
    (should (equal (funcall cell 1 nooga) "nooga ✓"))
    (should (equal (funcall cell 1 (kremvax-test--liker nil)) "Someone"))
    (should (equal (funcall cell 2 (kremvax-test--liker nil) (kremvax-test--liker nil)) "2 people"))
    (should (equal (funcall cell 1747 (kremvax-test--liker nil)) "1747 people"))
    (should (equal (funcall cell 2 nooga (kremvax-test--liker nil)) "nooga ✓ and 1 other"))
    (should (equal (funcall cell 2 nooga (kremvax-test--liker "Rex" '(distrusted . t)))
                   "nooga ✓ and Rex ✗"))
    (should (equal (funcall cell 3 nooga (kremvax-test--liker "Rex")) "nooga ✓ and 2 others"))
    ;; A long name is cut, and the marks and the number stay.
    (should (equal (funcall cell 1 (kremvax-test--liker long '(shares_trusted_name . t)))
                   "Someone With Quite a Long Nam… !"))
    (should (equal (funcall cell 2 nooga (kremvax-test--liker long)) "nooga ✓ and 1 other"))
    (should (equal (funcall cell 1748 (kremvax-test--liker long '(trusted . t)))
                   "Someone With … ✓ and 1747 others"))
    ;; Names are cleaned.
    (should (equal (funcall cell 1 (kremvax-test--liker (concat "Re" (string #x202e) "x\n\e[31m")))
                   "Rex [31m"))))

(ert-deftest kremvax-test-liked-post-title ()
  (let ((title (lambda (id excerpt)
                 (kremvax--liked-post-title
                  `((id . ,id) (thread . "1") (subject . "Tabs\e or\nspaces?") (excerpt . ,excerpt))))))
    (should (equal (funcall title "1" "I found a manual.") "Tabs or spaces?"))
    (should (equal (funcall title "2" (concat "It\thummed" (string #x202e) "."))
                   "It hummed."))
    ;; A reply that only quotes.
    (should (equal (funcall title "2" "") "Tabs or spaces?"))))

(ert-deftest kremvax-test-likes-who ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (set-buffer "*kremvax likes*")
    (should (eq (keymap-lookup (current-local-map) "L") #'kremvax-who-likes))
    ;; It is a group you don't follow, and likes of your posts arrive there.
    (pcase-dolist (`(,id . ,said)
                   `((,kremvax-test--hum . "Mara Lindqvist ✓ and 1 other like this")
                     (,kremvax-test--amber . "nooga ✓, Dan Ingalls, Bill Joy and 1 other like this")
                     (,kremvax-test--tabs . "nooga (not the nooga you trust) and Dan Ingalls like this")
                     (,kremvax-test--macros . "Mara Lindqvist ✓ and Bill Joy like this")))
      (goto-char (kremvax--line-with 'kremvax-liked-post id))
      (should (equal (kremvax-test--who-likes) said)))))

(ert-deftest kremvax-test-likes-moving ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (set-buffer "*kremvax likes*")
    (kremvax-likes-next-new)
    (kremvax-likes-next-new)
    (should (equal (kremvax-test--liked-post-at-point) kremvax-test--tabs))
    (should (equal (kremvax-test--messages (kremvax-likes-next-new))
                   '("No more posts with new likes")))
    (kremvax-likes-next)
    (should (equal (kremvax-test--liked-post-at-point) kremvax-test--macros))
    (should (equal (kremvax-test--messages (kremvax-likes-next)) '("No more posts")))
    (kremvax-likes-previous-new)
    (should (equal (kremvax-test--liked-post-at-point) kremvax-test--tabs))
    (kremvax-likes-previous)
    (kremvax-likes-previous)
    (should (equal (kremvax-test--liked-post-at-point) kremvax-test--hum))
    (should (equal (kremvax-test--messages (kremvax-likes-previous-new) (kremvax-likes-previous))
                   '("No earlier posts with new likes" "No earlier posts")))))

(ert-deftest kremvax-test-likes-open-and-quit ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (with-current-buffer "*kremvax likes*"
      (kremvax-likes-open))
    (should (member (concat "--json show " kremvax-test--hum) (kremvax-test--calls)))
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (with-current-buffer "*kremvax thread*"
      ;; On alice's post, and not at the top.
      (should (equal (kremvax-test--post-id) kremvax-test--hum))
      (should (looking-at-p "alice · .* · ♡ 2$"))
      (should kremvax--liked)
      (should-not kremvax--reply)
      (kremvax-thread-quit))
    ;; Back on the same line, with the dots as they were.
    (should (eq (window-buffer) (get-buffer "*kremvax likes*")))
    (should (equal (kremvax-test--dots) '(t t t nil)))
    (with-current-buffer "*kremvax likes*"
      (should (equal (kremvax-test--liked-post-at-point) kremvax-test--hum))
      (kremvax-likes-quit))
    (should-not (get-buffer "*kremvax likes*"))
    (should (eq (window-buffer) (get-buffer "*kremvax*")))
    ;; A thread opened from anywhere else isn't from Likes.
    (kremvax-thread-show kremvax-test--hum)
    (should-not (buffer-local-value 'kremvax--liked (get-buffer "*kremvax thread*")))))

(ert-deftest kremvax-test-likes-read-on ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (with-current-buffer "*kremvax likes*"
      (kremvax-likes-open))
    (delete-file (expand-file-name "calls" kremvax-test--dir))
    (kremvax-test--reply "threads" (kremvax-test--thread-list "comp.lang.lisp" '("one" 1)))
    (kremvax-test--reply "show-one" (kremvax-test--json "show-new"))
    (with-current-buffer "*kremvax thread*"
      ;; Replies to you first, when some are unread.
      (kremvax-test--reply "replies" (kremvax-test--json "replies"))
      (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                     '("End of the thread; SPC goes on to the replies to you")))
      (setq kremvax--next-group nil)
      (kremvax-test--reply "replies" kremvax-test--no-replies)
      (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                     '("End of the thread; SPC goes on to comp.lang.lisp")))
      ;; Not the other threads of this group, which you don't follow.
      (should-not (seq-find (lambda (call) (string-prefix-p "--json threads" call))
                            (kremvax-test--calls)))
      (kremvax-thread-next-unread-thread))
    ;; The list closes, but nothing that came meanwhile counts as seen.
    (should-not (get-buffer "*kremvax likes*"))
    (should-not (kremvax-test--settled-p))
    (with-current-buffer "*kremvax thread*"
      (should-not kremvax--liked)
      (kremvax-thread-quit))
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))
    ;; With nothing unread anywhere.
    (kremvax-likes)
    (with-current-buffer "*kremvax likes*"
      (kremvax-likes-open))
    (kremvax-test--reply "groups" kremvax-test--no-groups)
    (with-current-buffer "*kremvax thread*"
      (should (equal (kremvax-test--messages (kremvax-thread-next-unread-thread))
                     '("No more unread posts"))))))

(defmacro kremvax-test--choosing (choice &rest body)
  "Run BODY, and answer the question which person with CHOICE.
Return the question and the choices offered."
  (declare (indent 1) (debug t))
  `(let ((asked nil))
     (cl-letf (((symbol-function 'completing-read)
                (lambda (prompt table &rest _)
                  (setq asked (cons prompt (all-completions "" table)))
                  ,choice)))
       ,@body)
     (mapcar #'substring-no-properties asked)))

(ert-deftest kremvax-test-likes-trust-and-mute ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes)
    (kremvax-likes)
    (set-buffer "*kremvax likes*")
    (dolist (key '(("t" . kremvax-trust-author) ("x" . kremvax-distrust-author)
                   ("m" . kremvax-mute-author) ("M" . kremvax-mute-thread)))
      (should (eq (keymap-lookup kremvax-likes-mode-map (car key)) (cdr key))))
    ;; Two people like this one, so it asks.
    (goto-char (kremvax--line-with 'kremvax-liked-post kremvax-test--tabs))
    (kremvax-test--reply "mute-author" (kremvax-test--json "mute-copy"))
    (let ((messages nil))
      (should (equal (kremvax-test--choosing "nooga ! (npub1hkn6fn…4yvd)"
                       (setq messages (kremvax-test--messages (kremvax-mute-author))))
                     '("Mute which of them? "
                       "nooga ! (npub1hkn6fn…4yvd)" "Dan Ingalls (npub1vrstu0…ua88)")))
      (should (equal messages
                     '("Muted nooga: their posts are hidden here; nothing was published"))))
    (should (member "--json mute author npub1hkn6fn69a0j5rulppuvhhptr9vtlp55jszkk6zgk4yepwhrq0huqxq4yvd"
                    (kremvax-test--calls)))
    ;; Someone without a name is offered by key, and nobody is the default.
    (goto-char (kremvax--line-with 'kremvax-liked-post kremvax-test--hum))
    (let ((asked (kremvax-test--choosing ""
                   (should-error (kremvax-trust-author) :type 'user-error))))
      (should (equal (car asked) "Trust which of them? "))
      (should (equal (cdr asked) '("Mara Lindqvist ✓ (npub1a3j4r0…5zu8)" "npub1xqvxr8…stvy"))))
    (should (equal (car (kremvax-test--choosing ""
                          (should-error (kremvax-distrust-author) :type 'user-error)))
                   "Don't trust which of them? "))
    ;; The thread, and not the post, without asking.
    (kremvax-test--reply "mute-thread" (kremvax-test--json "mute-thread"))
    (should-not (kremvax-test--choosing "" (kremvax-mute-thread)))
    (let ((thread (alist-get 'thread (kremvax--liked-post-at-point))))
      (should-not (equal thread kremvax-test--hum))
      (should (member (concat "--json mute thread " thread) (kremvax-test--calls))))))

(ert-deftest kremvax-test-likes-one-person ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes "likes-collapse")
    (kremvax-likes)
    (set-buffer "*kremvax likes*")
    ;; Only nooga, whom you trust yourself, likes this one: no choice, but
    ;; the question that `t' asks anywhere.
    (goto-char (kremvax--line-with 'kremvax-liked-post kremvax-test--amber))
    (should-not (kremvax-test--choosing ""
                  (kremvax-test--asking (list nil)
                    (kremvax-trust-author))))
    (should (string-prefix-p "Stop trusting nooga (npub1" (car kremvax-test--questions)))))

(ert-deftest kremvax-test-likes-choose-in-a-crowd ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-likes "likes-flood")
    (kremvax-likes)
    (set-buffer "*kremvax likes*")
    (let ((asked (kremvax-test--choosing ""
                   (should-error (kremvax-mute-author) :type 'user-error))))
      (should (equal (car asked)
                     (format "Mute which of them (%d of the 2003 who like this)? "
                             (length (cdr asked))))))))

(ert-deftest kremvax-test-sync-summary-likes ()
  (should (equal (kremvax--sync-summary
                  (kremvax-test--parse (kremvax-test--json "sync-likes")))
                 "Synced: 1 new post.  1 new reply to you.  3 of your posts have new likes"))
  (let ((summary (lambda (new likes groups)
                   (kremvax--sync-summary
                    (kremvax-test--parse
                     (format "{\"sent\":[],\"unsent\":[],\"groups\":%s,\"replies\":[],\"mentions\":[],\"new_posts\":0,\"likes\":%s,\"relays\":[{\"url\":\"wss://one\",\"connected\":true,\"accepted\":0,\"new\":%d}]}"
                             groups likes new))))))
    (should (equal (funcall summary 1 "[\"a\"]" "[\"test.kremvax\"]")
                   "Synced: nothing new to read.  1 of your posts has new likes"))
    ;; A like taken back.
    (should (equal (funcall summary 1 "[]" "[\"test.kremvax\"]")
                   "Synced: nothing new to read"))
    (should (equal (funcall summary 2 "[\"a\",\"b\"]" "[]")
                   "Synced: nothing new to read.  2 of your posts have new likes.  You follow no groups, so only replies to you and likes of your posts were fetched"))))

;;;; A group you don't follow

(ert-deftest kremvax-test-thread-not-followed ()
  (kremvax-test--with-stand-in
    (kremvax-test--start-replies)
    (kremvax-thread-show kremvax-test--mention-below 'replies)
    (with-current-buffer "*kremvax thread*"
      (should (equal (car (last (kremvax-test--lines)))
                     "You don't follow comp.editors, so later posts may be missing: S looks for them"))
      (should-not (string-match-p "Punched cards had tabs" (buffer-string)))
      ;; The scan brings the answer below the mention.
      (kremvax-test--reply (concat "show-" "c0e889d3d63b362aec0312218637d2078839ce4005b335cfcb8edf31c1d01e91")
                           (kremvax-test--json "show-mentioned-scanned"))
      (kremvax-test--reply "browse-comp.editors" (kremvax-test--json "scan-editors"))
      (should (eq (keymap-lookup kremvax-thread-mode-map "S") #'kremvax-scan-group))
      (should (equal (kremvax-test--messages
                       (kremvax-scan-group)
                       (kremvax-test--wait-for-sync))
                     '("Scanning your relays for comp.editors..."
                       "Scanned your relays for comp.editors: 1 new post or profile")))
      (should (member "--json browse comp.editors --scan" (kremvax-test--calls)))
      (should (string-match-p "Punched cards had tabs" (buffer-string)))
      (should (equal (kremvax-test--post-id) kremvax-test--mention-below))
      ;; Once you follow the group, the note goes.
      (kremvax-test--reply
       "groups"
       (string-replace "comp.lang.lisp" "comp.editors" (kremvax-test--json "groups")))
      (kremvax--refresh-all)
      (should-not (string-match-p "You don't follow" (buffer-string))))))

(ert-deftest kremvax-test-followed-without-groups-buffer ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show")
    (should (equal (last (kremvax-test--calls t) 2) '("--json show fcf5629e" "--json groups")))
    (should kremvax--followed)
    (should-not (string-match-p "You don't follow" (buffer-string)))
    (kremvax-test--reply "groups" kremvax-test--no-groups)
    (revert-buffer)
    (should (string-match-p "You don't follow comp\\.lang\\.lisp" (buffer-string)))
    ;; A groups buffer drawn from another home says nothing about this one.
    (kremvax-test--reply "profile" (kremvax-test--json "profile"))
    (kremvax)
    (kremvax-test--reply "groups" (kremvax-test--json "groups"))
    (should-not (kremvax--followed-p "comp.lang.lisp"))
    (let ((kremvax-home "/tmp/kremvax-test/other"))
      (should (kremvax--followed-p "comp.lang.lisp")))))

(ert-deftest kremvax-test-threads-looked-into ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "threads" (kremvax-test--json "threads-looked-into"))
    (kremvax-threads "test.kremvax")
    (with-current-buffer "*kremvax: test.kremvax*"
      (let ((lines (kremvax-test--lines)))
        (should (equal (seq-take lines 2)
                       '("You don't follow test.kremvax, so a sync doesn't bring its new posts."
                         "S looks for them now, u subscribes.  Replies to you arrive either way.")))
        (should (string-match-p "^   Subject" (nth 2 lines)))
        (should (string-match-p "^ ● Who remembers their first terminal\\?" (nth 3 lines))))
      (should (equal (kremvax-test--thread-at-point) "Who remembers their first terminal?"))
      (should (eq (get-text-property (point-min) 'face) 'kremvax-note))
      (should (eq (keymap-lookup kremvax-threads-mode-map "S") #'kremvax-scan-group))
      (kremvax-test--reply "browse-test.kremvax" (kremvax-test--json "scan-editors"))
      (kremvax-scan-group)
      (kremvax-test--wait-for-sync))
    (should (member "--json browse test.kremvax --scan" (kremvax-test--calls)))))

;;;; Writing
;;
;; show-before.json is a thread of Guy Steele's with one reply, by Kaz
;; Ito.  show-reply.json has alice's reply to Kaz Ito too, not sent
;; yet; show-sent.json, after a sync sent it; show-deleted.json, after
;; alice deleted it.

(defconst kremvax-test--guy-thread
  "11b51b5511a24a75963727ecc29d1796ef55ba06a692a5fa976a32684f400799"
  "The id of the thread in show-before.json.")

(defconst kremvax-test--kaz-reply
  "7885d9af65430bbfda0aa34240ce5414262bdc0809054047409713f2fdc56af6"
  "The id of Kaz Ito's reply in show-before.json.")

(defconst kremvax-test--my-reply
  "1c84c99d97dc326c5a6b55d9646e94e3c4c8d1993b203dfed1cc93ff0638059f"
  "The id of alice's reply in show-reply.json.")

(defconst kremvax-test--my-thread
  "df57db0b23cd73d223a4467552a4282e3d924c14b7cbe5bc0864d826a6ce9b3a"
  "The id of the thread in post.json.")

(defconst kremvax-test--quoted
  (concat "Subject: Explaining the condition system to a Java programmer\n\n"
          "Kaz Ito wrote:\n"
          "> The handler runs *before* the stack unwinds. Start there.\n\n")
  "The draft in reply-draft.json.")

(defun kremvax-test--input ()
  "What the stand-in last read on standard input."
  (with-temp-buffer
    (insert-file-contents (expand-file-name "input" kremvax-test--dir))
    (buffer-string)))

(defun kremvax-test--drafts ()
  "The draft buffers."
  (seq-filter (lambda (buffer)
                (with-current-buffer buffer
                  (derived-mode-p 'kremvax-compose-mode)))
              (buffer-list)))

(defun kremvax-test--draft ()
  "Go to the draft buffer, which must be the only one."
  (let ((drafts (kremvax-test--drafts)))
    (should (= (length drafts) 1))
    (set-buffer (car drafts))))

(ert-deftest kremvax-test-writing-keys ()
  (dolist (map (list kremvax-groups-mode-map kremvax-threads-mode-map
                     kremvax-thread-mode-map))
    (should (eq (keymap-lookup map "a") #'kremvax-post)))
  (dolist (key '("f" "r"))
    (should (eq (keymap-lookup kremvax-thread-mode-map key) #'kremvax-reply)))
  (dolist (key '("F" "R"))
    (should (eq (keymap-lookup kremvax-thread-mode-map key) #'kremvax-reply-with-quote)))
  (should (eq (keymap-lookup kremvax-thread-mode-map "C") #'kremvax-delete-post))
  (should-not (keymap-lookup kremvax-thread-mode-map "D"))
  (should (eq (keymap-lookup kremvax-compose-mode-map "C-c C-c") #'kremvax-compose-send))
  (should (eq (keymap-lookup kremvax-compose-mode-map "C-c C-k") #'kremvax-compose-kill)))

(ert-deftest kremvax-test-post-from-groups ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (kremvax-test--reply "post" (kremvax-test--json "post-draft"))
    (with-current-buffer "*kremvax*"
      (call-interactively #'kremvax-post))
    (should (equal (car (last (kremvax-test--calls))) "--json post comp.lang.lisp --draft"))
    (kremvax-test--draft)
    (should (equal (buffer-name) "*kremvax new thread in comp.lang.lisp*"))
    (should (eq (window-buffer) (current-buffer)))
    (should (equal (buffer-string) "Group: comp.lang.lisp\nSubject: \n\n"))
    ;; Point waits after the empty Subject.
    (should (equal (buffer-substring (line-beginning-position) (point)) "Subject: "))
    (should (eolp))
    (should-not (buffer-modified-p))
    (should (equal (kremvax--compose-header)
                   " New thread in comp.lang.lisp · C-c C-c sends it · C-c C-k throws it away"))
    (insert "Restarts?")
    (font-lock-ensure)
    (should (eq (get-text-property 1 'face) 'kremvax-header))
    (should-not (get-text-property 8 'face))
    (should (eq (get-text-property (1- (point)) 'face) 'kremvax-subject))))

(ert-deftest kremvax-test-post-no-group ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (kremvax-test--reply "post" (kremvax-test--json "post-draft-no-group"))
    (with-current-buffer "*kremvax*"
      (goto-char (point-max))
      (call-interactively #'kremvax-post))
    (should (equal (car (last (kremvax-test--calls))) "--json post --draft"))
    (kremvax-test--draft)
    (should (equal (buffer-name) "*kremvax new thread*"))
    (should (equal (buffer-substring (line-beginning-position) (point)) "Group: "))
    (should (= (line-number-at-pos) 1))))

(ert-deftest kremvax-test-post-send ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "threads" (kremvax-test--thread-list "comp.lang.lisp" '("abc" 1)))
    (kremvax)
    (kremvax-threads "comp.lang.lisp")
    (kremvax-test--reply "post.once" (kremvax-test--json "post-draft"))
    (kremvax-test--reply "post" (kremvax-test--json "post"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-sent"))
    (with-current-buffer "*kremvax: comp.lang.lisp*"
      (call-interactively #'kremvax-post))
    (kremvax-test--draft)
    (insert "Restarts in Emacs Lisp?")
    (goto-char (point-max))
    (insert "Does Emacs Lisp have anything like restarts?\n")
    (kremvax-test--reply "threads" (kremvax-test--thread-list
                                    "comp.lang.lisp" '("abc" 1) (list kremvax-test--my-thread 0)))
    (should (equal (kremvax-test--messages
                     (kremvax-compose-send)
                     (kremvax-test--wait-for-sync))
                   '("Posted \"Restarts in Emacs Lisp?\" in comp.lang.lisp; syncing to send it"
                     "Synced: nothing new, 2 sent")))
    (should (equal (kremvax-test--input)
                   (concat "Group: comp.lang.lisp\nSubject: Restarts in Emacs Lisp?\n\n"
                           "Does Emacs Lisp have anything like restarts?\n")))
    ;; The Group header decides, so the group isn't on the command line.
    (let ((calls (cdr (member "--json post comp.lang.lisp --draft" (kremvax-test--calls)))))
      (should (equal (car calls) "--json post --file -"))
      (should (member "--json threads comp.lang.lisp" calls))
      (should (member "--json sync" calls)))
    (should-not (kremvax-test--drafts))
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))
    (with-current-buffer "*kremvax: comp.lang.lisp*"
      (should (equal (get-text-property (line-beginning-position) 'kremvax-thread)
                     kremvax-test--my-thread))
      (should (= (window-point) (point))))))

(ert-deftest kremvax-test-post-no-sync ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "post.once" (kremvax-test--json "post-draft"))
    (kremvax-test--reply "post" (kremvax-test--json "post"))
    (kremvax-post "comp.lang.lisp")
    (kremvax-test--draft)
    (insert "Restarts in Emacs Lisp?\n\nDoes Emacs Lisp have anything like restarts?")
    (let ((kremvax-sync-after-post nil))
      (should (equal (kremvax-test--messages (kremvax-compose-send))
                     '("Posted \"Restarts in Emacs Lisp?\" in comp.lang.lisp; it goes to your relays with the next sync (g)"))))
    (should-not (kremvax--syncing-p))
    (should-not (member "--json sync" (kremvax-test--calls)))))

(ert-deftest kremvax-test-post-draft-error ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "post.once" (kremvax-test--json "post-draft"))
    (kremvax-test--reply "post" (kremvax-test--json "draft-subject") 1)
    (kremvax-post "comp.lang.lisp")
    (kremvax-test--draft)
    (goto-char (point-max))
    (insert "No subject.\n")
    (let ((err (should-error (kremvax-compose-send) :type 'user-error)))
      (should (equal (cadr err) "Not sent: a new thread needs a subject")))
    ;; The draft stays, as it was.
    (kremvax-test--draft)
    (should (equal (buffer-string) "Group: comp.lang.lisp\nSubject: \n\nNo subject.\n"))
    (should (eq (window-buffer) (current-buffer)))
    (kremvax-test--reply "post" (kremvax-test--json "post-bad-group") 1)
    (let ((err (should-error (kremvax-compose-send) :type 'user-error)))
      (should (equal (cadr err) "Not sent: character ' ' is not allowed")))
    (kremvax-test--reply "post" (kremvax-test--json "not-initialized") 1)
    (let ((err (should-error (kremvax-compose-send) :type 'user-error)))
      (should (equal (cadr err)
                     "Not sent: Kremvax has no identity here yet: M-x kremvax offers to make one")))
    (kremvax-test--draft)
    (should-not (kremvax--syncing-p))))

(ert-deftest kremvax-test-reply ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-before")
    (kremvax-test--find "Kaz Ito")
    (kremvax-test--reply "reply" (kremvax-test--json "reply-draft"))
    (call-interactively #'kremvax-reply)
    (should (equal (car (last (kremvax-test--calls)))
                   (concat "--json reply " kremvax-test--kaz-reply " --draft")))
    ;; As Gnus's followup: the subject, and an empty body.
    (kremvax-test--draft)
    (should (equal (buffer-name) "*kremvax reply to Kaz Ito*"))
    (should (equal (buffer-string)
                   "Subject: Explaining the condition system to a Java programmer\n\n"))
    (should (eobp))
    (should (equal (kremvax--compose-header)
                   " Reply to Kaz Ito · C-c C-c sends it · C-c C-k throws it away"))
    (kill-buffer)
    (set-buffer "*kremvax thread*")
    (call-interactively #'kremvax-reply-with-quote)
    (kremvax-test--draft)
    (should (equal (buffer-string) kremvax-test--quoted))
    (should (eobp))
    (font-lock-ensure)
    (should (eq (get-text-property 1 'face) 'kremvax-header))
    (should (eq (get-text-property 12 'face) 'kremvax-subject))
    (kremvax-test--find "Kaz Ito wrote:")
    (should-not (get-text-property (point) 'face))
    (forward-line 1)
    (should (eq (get-text-property (point) 'face) 'kremvax-quote))
    (set-buffer "*kremvax thread*")
    (goto-char (point-min))
    (let ((err (should-error (kremvax-reply) :type 'user-error)))
      (should (equal (cadr err) "No post here")))))

(ert-deftest kremvax-test-reply-send ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-before")
    (kremvax-test--find "Kaz Ito")
    (kremvax-test--reply "reply.once" (kremvax-test--json "reply-draft"))
    (kremvax-test--reply "reply" (kremvax-test--json "reply"))
    (kremvax-test--reply "show" (kremvax-test--json "show-reply"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-sent") nil nil 0.3)
    (kremvax-reply-with-quote)
    (kremvax-test--draft)
    (insert "And that is what makes restarts possible.\n")
    (should (equal (kremvax-test--messages (kremvax-compose-send))
                   '("Posted your reply in \"Explaining the condition system to a Java programmer\"; syncing to send it")))
    (should (equal (kremvax-test--input)
                   (concat kremvax-test--quoted "And that is what makes restarts possible.\n")))
    (should (member (concat "--json reply " kremvax-test--kaz-reply " --file -")
                    (kremvax-test--calls)))
    (should-not (kremvax-test--drafts))
    ;; Your reply shows at once, not sent yet, with point on it.
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (with-current-buffer "*kremvax thread*"
      (should (looking-at-p "alice · [-0-9: ]+ · not sent yet$"))
      (should (equal (kremvax-test--post-id) kremvax-test--my-reply))
      (should (= (window-point) (point))))
    ;; The sync sends it, and the thread is drawn again without the note.
    (kremvax-test--reply "show" (kremvax-test--json "show-sent"))
    (kremvax-test--wait-for-sync)
    (with-current-buffer "*kremvax thread*"
      (should (looking-at-p "alice · [-0-9: ]+$"))
      (should-not (string-search "not sent yet" (buffer-string))))))

(defun kremvax-test--send-mentioning (&optional json)
  "Send a new thread that Kremvax answers with JSON, or \"post-mentions\"."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "post.once" (kremvax-test--json "post-draft"))
  (kremvax-post "test.kremvax")
  (kremvax-test--draft)
  (insert "Trying it\n\n@nooga and @nobody, hello.")
  (kremvax-test--reply "post" (or json (kremvax-test--json "post-mentions")))
  (kremvax-compose-send))

(ert-deftest kremvax-test-post-mentions ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "sync" (kremvax-test--json "sync-sent"))
    (should (equal (kremvax-test--messages
                     (kremvax-test--send-mentioning)
                     (kremvax-test--wait-for-sync))
                   '("Posted \"Trying it\" in test.kremvax, mentioning nooga ✓ and Don Knuth; syncing to send it"
                     "Synced: nothing new, 2 sent.  @nobody and @mara aren't anyone you trust, so they stayed text: paste their npubs to mention them")))
    ;; The note is said once.
    (should (equal (kremvax-test--messages (kremvax-sync) (kremvax-test--wait-for-sync))
                   '("Syncing..." "Synced: nothing new, 2 sent")))))

(ert-deftest kremvax-test-post-mentions-no-sync ()
  (kremvax-test--with-stand-in
    (let ((kremvax-sync-after-post nil))
      (should (equal (kremvax-test--messages (kremvax-test--send-mentioning))
                     '("Posted \"Trying it\" in test.kremvax, mentioning nooga ✓ and Don Knuth; it goes to your relays with the next sync (g).  @nobody and @mara aren't anyone you trust, so they stayed text: paste their npubs to mention them"))))
    (should-not kremvax--sync-notes)))

(ert-deftest kremvax-test-post-mentions-sync-fails ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "sync" "{\"error\":{\"kind\":\"error\",\"message\":\"the disk is full\"}}" 1)
    (should (equal (cadr (kremvax-test--messages
                           (kremvax-test--send-mentioning
                            (string-replace ",\"mara\"" "" (kremvax-test--json "post-mentions")))
                           (kremvax-test--wait-for-sync)))
                   "Sync failed: kremvax: the disk is full.  @nobody isn't anyone you trust, so it stayed text: paste their npub to mention them"))))

(ert-deftest kremvax-test-post-mentions-while-syncing ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "sync.once" (kremvax-test--json "sync") nil nil 0.5)
    (kremvax-test--reply "sync" (kremvax-test--json "sync-sent"))
    (let ((messages (kremvax-test--messages
                      (kremvax-sync)
                      (kremvax-test--send-mentioning)
                      (kremvax-test--wait-for-sync))))
      ;; The sync that sends the post is the second, and replaces what
      ;; the first says, so both say the note.
      (should (= (length messages) 4))
      (should (string-prefix-p "Synced: 5 new posts.  @nobody and @mara " (nth 2 messages)))
      (should (string-prefix-p "Synced: nothing new, 2 sent.  @nobody and @mara " (nth 3 messages))))
    (should-not kremvax--sync-notes)))

(ert-deftest kremvax-test-reply-mentions ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-mentions")
    (kremvax-test--find "Don Knuth")
    (kremvax-test--reply "reply.once" (kremvax-test--json "reply-draft"))
    (kremvax-test--reply "reply" (kremvax-test--json "reply-mentions"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-sent"))
    (kremvax-reply)
    (kremvax-test--draft)
    (insert "Thanks, @nooga and @nobody.")
    (should (equal (car (kremvax-test--messages
                          (kremvax-compose-send)
                          (kremvax-test--wait-for-sync)))
                   "Posted your reply in \"Who knows about mentions?\", mentioning nooga ✓; syncing to send it"))))

(ert-deftest kremvax-test-post-two-called ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "post.once" (kremvax-test--json "post-draft"))
    (kremvax-test--reply "post" (kremvax-test--json "post-two-called") 1)
    (kremvax-post "test.kremvax")
    (kremvax-test--draft)
    (insert "Again\n\n@nooga?")
    (let ((err (should-error (kremvax-compose-send) :type 'user-error)))
      (should (equal (cadr err)
                     "Not sent: @nooga could mean 2 people you trust: nooga (npub1h86wnh…8uw8); nooga (npub1n6m9tg…pmvh). Paste the npub of the one you mean instead of @nooga")))
    (kremvax-test--draft)))

(ert-deftest kremvax-test-and-list ()
  (should (equal (kremvax--and-list nil) ""))
  (should (equal (kremvax--and-list '("a")) "a"))
  (should (equal (kremvax--and-list '("a" "b")) "a and b"))
  (should (equal (kremvax--and-list '("a" "b" "c")) "a, b and c")))

(ert-deftest kremvax-test-compose-kill ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-before")
    (kremvax-test--find "Kaz Ito")
    (kremvax-test--reply "reply" (kremvax-test--json "reply-draft"))
    (kremvax-reply-with-quote)
    (kremvax-test--draft)
    ;; Nothing written: no question.
    (should (equal (kremvax-test--asking nil
                     (kremvax-test--messages (kremvax-compose-kill)))
                   '("Draft thrown away; nothing was posted")))
    (should-not (kremvax-test--drafts))
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (set-buffer "*kremvax thread*")
    (kremvax-reply-with-quote)
    (kremvax-test--draft)
    (insert "Not sure yet.")
    (kremvax-test--asking (list nil)
      (kremvax-compose-kill))
    (should (equal kremvax-test--questions '("Throw this draft away? ")))
    (kremvax-test--draft)
    (kremvax-test--asking (list t)
      (kremvax-compose-kill))
    (should-not (kremvax-test--drafts))
    (should-not (seq-find (lambda (call) (string-search "--file" call))
                          (kremvax-test--calls)))))

(ert-deftest kremvax-test-post-words ()
  (should (equal (kremvax--post-words '((body . "Kaz Ito wrote:\n> Start there.\n\nAnd that.")))
                 "\"And that.\""))
  (should (equal (kremvax--post-words
                  '((body . "Note: this is mine,\nand it runs on and on past fifty characters, see")))
                 "\"Note: this is mine, and it runs on and on past fi…\""))
  (let ((post (aref (alist-get 'posts (kremvax-test--parse (kremvax-test--json "show-my-mention"))) 0)))
    (should (equal (kremvax--post-words post) "\"@nooga ✓ and @nobody, hello. @Don Knuth, @mara?\"")))
  (should (equal (kremvax--post-words `((body . "> only a quote") (created_at . 1000)))
                 (format-time-string "of %Y-%m-%d %H:%M" 1000))))

(ert-deftest kremvax-test-delete ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-sent")
    (kremvax-test--find "alice")
    (kremvax-test--reply "delete" (kremvax-test--json "delete"))
    (kremvax-test--reply "show" (kremvax-test--json "show-deleted"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (should (equal (kremvax-test--asking (list t)
                     (kremvax-test--messages
                       (call-interactively #'kremvax-delete-post)
                       (kremvax-test--wait-for-sync)))
                   '("Deleted your post; syncing to ask your relays to delete it"
                     "Synced: 5 new posts")))
    (should (equal kremvax-test--questions
                   '("Delete your post \"And that is what makes restarts possible.\"? ")))
    (should (equal (seq-drop (kremvax-test--calls) 2)
                   (list (concat "--json delete " kremvax-test--my-reply " --yes")
                         (concat "--json show " kremvax-test--guy-thread)
                         "--json sync"
                         (concat "--json show " kremvax-test--guy-thread))))
    ;; Point stays on the post, now deleted.
    (should (looking-at-p "alice · [-0-9: ]+\n"))
    (should (equal (kremvax-test--post-id) kremvax-test--my-reply))
    (forward-line 1)
    (should (looking-at-p "(deleted)$"))))

(ert-deftest kremvax-test-delete-no-sync ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-sent")
    (kremvax-test--find "alice")
    (kremvax-test--reply "delete" (kremvax-test--json "delete"))
    (kremvax-test--reply "show" (kremvax-test--json "show-deleted"))
    (let ((kremvax-sync-after-post nil))
      (should (equal (kremvax-test--asking (list t)
                       (kremvax-test--messages (kremvax-delete-post)))
                     '("Deleted your post here; your relays are asked to delete it at the next sync (g)"))))
    (should-not (kremvax--syncing-p))))

(ert-deftest kremvax-test-delete-refused ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-sent")
    ;; Asked, and told no.
    (kremvax-test--find "alice")
    (kremvax-test--asking (list nil)
      (kremvax-delete-post))
    (should (= (length kremvax-test--questions) 1))
    ;; Someone else's post: no question.
    (kremvax-test--find "Kaz Ito")
    (let ((err (should-error (kremvax-test--asking nil (kremvax-delete-post))
                             :type 'user-error)))
      (should (equal (cadr err) "That's Kaz Ito's post: you can only delete your own")))
    (goto-char (point-min))
    (let ((err (should-error (kremvax-delete-post) :type 'user-error)))
      (should (equal (cadr err) "No post here")))
    (should (= (length (kremvax-test--calls)) 2))
    ;; Should Kremvax disagree that the post is yours, it says so.
    (kremvax-test--find "alice")
    (kremvax-test--reply "delete" (kremvax-test--json "not-your-post") 1)
    (let ((err (should-error (kremvax-test--asking (list t) (kremvax-delete-post))
                             :type 'user-error)))
      (should (equal (cadr err) "You can only delete your own posts")))
    (should-not (kremvax--syncing-p))))

(ert-deftest kremvax-test-delete-deleted ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-deleted")
    (kremvax-test--find "alice")
    (let ((err (should-error (kremvax-test--asking nil (kremvax-delete-post))
                             :type 'user-error)))
      (should (equal (cadr err) "That post is deleted already")))))

;;;; Likes
;;
;; show-likes.json is a thread that nooga started: Mara Lindqvist, Bill
;; Joy, Dan Ingalls and someone with no profile like the first post, and
;; nooga and Dan Ingalls like Bill Joy's reply and alice's.  Mara's reply
;; is deleted, and nobody likes Dan's.  In show-liked.json alice likes
;; Bill Joy's; in show-likes-muted.json she has muted Dan Ingalls, and in
;; show-likes-collapse.json she collapses people she doesn't know.
;; show-likes-not-followed.json is a thread in a group she doesn't follow,
;; and show-likes-flood.json an ad that 1747 new keys like.

(defconst kremvax-test--joys-reply
  "bb6c685069d97c457bba386ff56b688e4bb8f9543074a45ffbe06a1babd08eab"
  "The id of Bill Joy's reply in show-likes.json.")

(defun kremvax-test--open-likes (json)
  "Open the thread recorded as JSON, in a group you follow."
  (kremvax-test--reply "groups" "{\"groups\":[{\"group\":\"test.kremvax\"}]}")
  (kremvax-test--open-thread json))

(defun kremvax-test--heart ()
  "The heart on this line, with its text properties, or nil."
  (save-excursion
    (beginning-of-line)
    (and (re-search-forward "[♡♥] [0-9]+" (line-end-position) t)
         (match-string 0))))

(defun kremvax-test--hearts ()
  "The heart of each post in this buffer, without its properties, or nil."
  (goto-char (point-min))
  (let ((hearts nil))
    (while (kremvax--next-line-where 'kremvax-post-start 1)
      (let ((heart (kremvax-test--heart)))
        (push (and heart (substring-no-properties heart)) hearts)))
    (nreverse hearts)))

(defun kremvax-test--who-likes ()
  "The message of `kremvax-who-likes' on the post at point."
  (let ((messages (kremvax-test--messages (kremvax-who-likes))))
    (should (= (length messages) 1))
    (substring-no-properties (car messages))))

(ert-deftest kremvax-test-like-keys ()
  (should (eq (keymap-lookup kremvax-thread-mode-map "l") #'kremvax-like-post))
  (should (eq (keymap-lookup kremvax-thread-mode-map "L") #'kremvax-who-likes))
  (should (eq (keymap-lookup kremvax-groups-mode-map "L") #'kremvax-likes)))

(ert-deftest kremvax-test-hearts ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-likes "show-likes")
    (should (equal (kremvax-test--hearts) '("♡ 4" "♡ 2" nil nil "♡ 2")))
    (kremvax-test--find "nooga ✓")
    (should (looking-at-p "nooga ✓ · [-0-9: ]+ · new · ♡ 4$"))
    (let ((heart (kremvax-test--heart)))
      (should (eq (get-text-property 0 'face heart) 'kremvax-hidden))
      (should (equal (substring-no-properties (get-text-property 0 'help-echo heart))
                     "Mara Lindqvist ✓, Bill Joy, Dan Ingalls and 1 other like this")))
    (kremvax-test--open-likes "show-liked")
    (should (equal (kremvax-test--hearts) '("♡ 4" "♥ 3" nil nil "♡ 2")))
    (kremvax-test--find "Bill Joy")
    (should (eq (get-text-property 0 'face (kremvax-test--heart)) 'kremvax-liked))))

(ert-deftest kremvax-test-hearts-not-counted ()
  ;; A reading mode and mutes change the numbers, and a post with only
  ;; likes that don't count has no heart.
  (dolist (case '(("show-likes-collapse" "♡ 1" nil "♡ 1")
                  ;; Dan Ingalls's reply is a folded line.
                  ("show-likes-muted" "♡ 3" "♥ 2" nil "♡ 1")
                  ("show-likes-flood" "♡ 1747")
                  ("show-likes-flood-collapse" nil)
                  ("show-likes-not-followed" nil nil)))
    (kremvax-test--with-stand-in
      (kremvax-test--open-likes (car case))
      (ert-info ((car case))
        (should (equal (kremvax-test--hearts) (cdr case)))))))

(ert-deftest kremvax-test-who-likes ()
  (pcase-dolist (`(,json . ,cases)
                 '(("show-likes"
                    ("nooga ✓" . "Mara Lindqvist ✓, Bill Joy, Dan Ingalls and 1 other like this")
                    ("Bill Joy" . "nooga ✓ and Dan Ingalls like this")
                    ("Dan Ingalls" . "No likes yet")
                    ("alice" . "nooga ✓ and Dan Ingalls like this"))
                   ("show-liked"
                    ("Bill Joy" . "You, nooga ✓ and Dan Ingalls like this"))
                   ("show-likes-muted"
                    ("alice" . "nooga ✓ likes this.  Not counted: 1 from someone you muted"))
                   ("show-likes-collapse"
                    ("nooga ✓" . "Mara Lindqvist ✓ likes this.  Not counted: 3 from people you don't know")
                    ("alice" . "nooga ✓ likes this.  Not counted: 1 from someone you don't know"))
                   ("show-likes-flood"
                    ("Rex" . "1747 people like this"))
                   ("show-likes-flood-collapse"
                    ("Rex" . "No likes that count.  Not counted: 1747 from people you don't know"))))
    (kremvax-test--with-stand-in
      (kremvax-test--open-likes json)
      (pcase-dolist (`(,who . ,said) cases)
        (ert-info ((concat json ", " who))
          (kremvax-test--find who)
          (should (equal (kremvax-test--who-likes) said))
          ;; Also from the post's text.
          (forward-line 1)
          (should (equal (kremvax-test--who-likes) said)))))))

(ert-deftest kremvax-test-likes-text ()
  (let ((kremvax--followed t)
        (person (lambda (name &rest more)
                  `((name . ,name) (npub . "npub1f99hdq58hn74huaxa6kzp2a4sfx4ttrz7j8as6g2uulthaza6ptsaf24q8")
                    ,@more)))
        (text (lambda (count mine hidden muted &rest people)
                (substring-no-properties
                 (kremvax--likes-text
                  `((likes (count . ,count) (mine . ,mine) (hidden . ,hidden) (muted . ,muted)
                           (people . ,(vconcat people)))))))))
    (should (equal (funcall text 1 t 0 0 (funcall person "alice")) "You like this"))
    ;; You are named even without a profile.
    (should (equal (funcall text 2 t 0 0 (funcall person "npub1f99hdq…24q8")
                            (funcall person "npub1f99hdq…24q8"))
                   "You and 1 other like this"))
    (should (equal (funcall text 1748 t 0 0 (funcall person "alice"))
                   "You and 1747 others like this"))
    (should (equal (funcall text 1 nil 0 0 (funcall person "npub1f99hdq…24q8"))
                   "1 person likes this"))
    (should (equal (funcall text 1 nil 2 3 (funcall person "nooga" '(trusted . t)))
                   "nooga ✓ likes this.  Not counted: 2 from people you don't know and 3 from people you muted"))
    ;; A copied name is spelled out, and a name is cleaned.
    (should (equal (funcall text 2 nil 0 0
                            (funcall person "nooga" '(shares_trusted_name . t))
                            (funcall person (concat "Re" (string #x202e) "x\e")))
                   "nooga (not the nooga you trust) and Rex like this"))
    ;; Before alpha.13 there were none.
    (should (equal (kremvax--likes-text '((id . "1"))) "No likes yet"))
    (should (equal (kremvax--heart '((id . "1"))) ""))))

(ert-deftest kremvax-test-likes-not-followed ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-likes-not-followed")
    (should-not kremvax--followed)
    (kremvax-test--find "nooga ✓ ·")
    (should (equal (kremvax-test--who-likes)
                   "No likes here yet.  You don't follow comp.editors, so other people's likes aren't fetched"))
    (let ((post (kremvax--post-at-point)))
      (setf (alist-get 'likes post)
            (alist-get 'likes (kremvax-test--parse (kremvax-test--json "like"))))
      (should (equal (kremvax-test--who-likes)
                     "You, nooga ✓ and Dan Ingalls like this.  You don't follow comp.editors, so other people's likes aren't fetched"))
      ;; Likes of your own posts arrive in any group.
      (setf (alist-get 'mine post) t)
      (should (equal (kremvax-test--who-likes) "You, nooga ✓ and Dan Ingalls like this")))))

(ert-deftest kremvax-test-like ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-likes "show-likes")
    (kremvax-test--reply "like" (kremvax-test--json "like"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-like"))
    (kremvax-test--find "An ADM-3A")
    (forward-char 6)
    (should (equal (kremvax-test--messages (kremvax-like-post))
                   '("You like Bill Joy's post; syncing to send it")))
    ;; The heart is filled at once, without a `show', and point stays.
    (should (looking-at-p "-3A"))
    (save-excursion
      (should (equal (kremvax-test--hearts) '("♡ 4" "♥ 3" nil nil "♡ 2"))))
    (should (string-search "Bill Joy · " (buffer-string)))
    ;; The new posts still say new.
    (should (= (how-many " · new" (point-min) (point-max)) 4))
    ;; Point stays when the sync ends too.
    (kremvax-test--reply "show" (kremvax-test--json "show-liked"))
    (should (equal (kremvax-test--messages (kremvax-test--wait-for-sync))
                   '("Synced: nothing new, 2 sent")))
    (should (looking-at-p "-3A"))
    (should (equal (seq-drop (kremvax-test--calls) 2)
                   (list (concat "--json like " kremvax-test--joys-reply)
                         "--json sync"
                         "--json show e4d2e75c1480049cf06729ce4e7748984cc2a60349cf3d927d7cfd3bfff5ce05")))
    (should (= (how-many " · new" (point-min) (point-max)) 4))
    (save-excursion
      (should (equal (kremvax-test--hearts) '("♡ 4" "♥ 3" nil nil "♡ 2"))))))

(ert-deftest kremvax-test-unlike ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-likes "show-liked")
    (kremvax-test--reply "unlike" (kremvax-test--json "unlike"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-like"))
    (kremvax-test--find "Bill Joy")
    (should (equal (kremvax-test--messages (kremvax-like-post))
                   '("You no longer like Bill Joy's post; syncing to take that back")))
    (should (looking-at-p "Bill Joy · [-0-9: ]+ · ♡ 2$"))
    (kremvax-test--wait-for-sync)
    (should (equal (seq-take (seq-drop (kremvax-test--calls) 2) 2)
                   (list (concat "--json unlike " kremvax-test--joys-reply) "--json sync")))))

(ert-deftest kremvax-test-like-no-sync ()
  (kremvax-test--with-stand-in
    (let ((kremvax-sync-after-post nil))
      (kremvax-test--open-likes "show-likes")
      (kremvax-test--reply "like" (kremvax-test--json "like"))
      (kremvax-test--reply "unlike" (kremvax-test--json "unlike"))
      (kremvax-test--find "Bill Joy")
      (should (equal (kremvax-test--messages (kremvax-like-post) (kremvax-like-post))
                     '("You like Bill Joy's post; it goes to your relays with the next sync (g)"
                       "You no longer like Bill Joy's post; your relays are asked to delete the like at the next sync (g)")))
      (should (looking-at-p "Bill Joy · [-0-9: ]+ · new · ♡ 2$"))
      (should-not (kremvax--syncing-p)))))

(ert-deftest kremvax-test-like-unchanged ()
  ;; You liked it, or took that back, elsewhere since the thread was drawn.
  (kremvax-test--with-stand-in
    (kremvax-test--open-likes "show-likes")
    (kremvax-test--reply "like" (kremvax-test--json "like-again"))
    (kremvax-test--reply "unlike" (kremvax-test--changed "unlike"))
    (kremvax-test--find "Bill Joy")
    (should (equal (kremvax-test--messages (kremvax-like-post))
                   '("You already like Bill Joy's post")))
    (should (equal (substring-no-properties (kremvax-test--heart)) "♥ 3"))
    (should (equal (kremvax-test--messages (kremvax-like-post))
                   '("You didn't like Bill Joy's post, so nothing changed")))
    (should (equal (substring-no-properties (kremvax-test--heart)) "♡ 2"))
    (should-not (kremvax--syncing-p))))

(ert-deftest kremvax-test-like-while-syncing ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-likes "show-likes")
    (kremvax-test--reply "like" (kremvax-test--json "like"))
    (kremvax-test--reply "unlike" (kremvax-test--json "unlike"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-like") nil nil 0.3)
    (kremvax-test--find "Bill Joy")
    (should (equal (kremvax-test--messages
                     (dotimes (_ 3)
                       (kremvax-like-post)))
                   '("You like Bill Joy's post; syncing to send it"
                     "You no longer like Bill Joy's post; syncing to take that back; that starts when the sync running now ends"
                     "You like Bill Joy's post; syncing to send it; that starts when the sync running now ends")))
    (kremvax-test--wait-for-sync)
    ;; One more sync for both.
    (should (= (seq-count (lambda (call) (equal call "--json sync")) (kremvax-test--calls))
               2))))

(ert-deftest kremvax-test-like-refused ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-likes "show-likes")
    (dolist (case '(("alice" "You can't like your own post" nil)
                    ("(deleted)" "That post was deleted" t)
                    ("Who remembers" "No post here" t)))
      (kremvax-test--find (car case))
      (let ((err (should-error (kremvax-like-post) :type 'user-error)))
        (should (equal (cadr err) (nth 1 case))))
      (when (nth 2 case)
        (let ((err (should-error (kremvax-who-likes) :type 'user-error)))
          (should (equal (cadr err) (nth 1 case))))))
    (should (= (length (kremvax-test--calls)) 2))
    ;; Its author deleted it since the thread was drawn.
    (kremvax-test--find "Bill Joy")
    (kremvax-test--reply "like" (kremvax-test--json "like-deleted") 1)
    (let ((err (should-error (kremvax-like-post) :type 'user-error)))
      (should (string-match-p "the author of [0-9a-f]+ deleted it" (cadr err))))
    (should (equal (substring-no-properties (kremvax-test--heart)) "♡ 2"))
    (should-not (kremvax--syncing-p))))

(ert-deftest kremvax-test-like-folded ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-likes "show-likes-muted")
    (kremvax-test--reply "like" (kremvax-test--json "like"))
    (kremvax-test--find "Dan Ingalls · muted: RET shows it")
    (dolist (command '(kremvax-like-post kremvax-who-likes))
      (let ((err (should-error (funcall command) :type 'user-error)))
        (should (equal (cadr err) "RET shows what is folded here first"))))
    (kremvax-thread-toggle)
    (should (looking-at-p "Dan Ingalls · .* · muted: RET hides it$"))
    (should (equal (kremvax-test--who-likes) "No likes yet")))
  (kremvax-test--with-stand-in
    (kremvax-test--open-likes "show-likes-collapse")
    (kremvax-test--find "(1 post from")
    (let ((err (should-error (kremvax-like-post) :type 'user-error)))
      (should (equal (cadr err) "RET shows what is folded here first")))
    (kremvax-thread-toggle)
    ;; The line that folds them again isn't a post.
    (let ((err (should-error (kremvax-like-post) :type 'user-error)))
      (should (equal (cadr err) "No post here")))
    (kremvax-test--find "Bill Joy")
    (should (equal (kremvax-test--who-likes)
                   "You and nooga ✓ like this.  Not counted: 1 from someone you don't know"))))

;;;; Keeping the place

(defun kremvax-test--long-thread (&rest more)
  "A thread of one post with sixty lines, and the posts MORE, as JSON."
  (json-serialize
   `((id . "1") (group . "test.kremvax") (subject . "Long") (mode . "everyone")
     (muted . :null)
     (posts . ,(vconcat
                (cons `((id . "1") (author (name . "nooga") (npub . "npub1")) (depth . 0)
                        (created_at . 1000)
                        (body . ,(mapconcat (lambda (n) (format "Line %d." n))
                                            (number-sequence 1 60) "\n")))
                      more)))
     (lines . ,(vconcat (seq-map-indexed (lambda (_ index) `((post . ,index) (depth . 0)))
                                         (cons 1 more)))))))

(ert-deftest kremvax-test-redraw-keeps-the-place ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "show" (kremvax-test--long-thread))
    (save-window-excursion
      (kremvax-thread-show "1")
      (kremvax-test--find "Line 30.")
      (forward-char 5)
      (set-window-start nil (save-excursion (kremvax-test--find "Line 25.") (point)))
      (revert-buffer)
      (should (looking-at-p "30\\.$"))
      (should (= (window-point) (point)))
      (goto-char (window-start))
      (should (looking-at-p "Line 25\\.$"))
      ;; A line that reads differently, as when you trust someone it
      ;; mentions: the same line.
      (kremvax-test--find "Line 30.")
      (kremvax-test--reply "show" (string-replace "Line 30." "Line thirty."
                                                  (kremvax-test--long-thread)))
      (revert-buffer)
      (should (looking-at-p "Line thirty\\.$"))
      ;; A line that is gone: the first line of its post.
      (kremvax-test--find "Line 60.")
      (kremvax-test--reply "show" (string-replace "\\nLine 60." ""
                                                  (kremvax-test--long-thread)))
      (revert-buffer)
      (should (looking-at-p "nooga · "))
      ;; Another thread starts at its top, wherever this one was.
      (kremvax-test--find "Line 50.")
      (set-window-start nil (point))
      (kremvax-test--reply "show" (string-replace "\"id\":\"1\"" "\"id\":\"2\""
                                                  (kremvax-test--long-thread)))
      (kremvax-thread-show "2")
      (should (= (window-start) (point-min)))
      (should (= (point) (point-min)))
      ;; At the top, it stays at the top.
      (goto-char (point-min))
      (set-window-start nil (point-min))
      (revert-buffer)
      (should (= (point) (point-min)))
      (should (= (window-start) (point-min))))))

;;;; Browse
;;
;; browse-tree.json is Browse after a scan of the samples, in collapse
;; mode, with comp.lang.lisp subscribed.  comp.lang and sci.math are
;; groups with groups under them, and asknostr, foodstr and xmr are
;; the groups of other clients.  browse-subscribed-only.json is the
;; same home before any scan, and browse-scan.json its first scan.
;; The stand-in gives `browse --scan' the reply named browse---scan.

(defconst kremvax-test--now 1797622400
  "A time shortly after the last post in browse-tree.json.")

(defconst kremvax-test--browse-folded
  '("   alt.folklore.computers                    2 threads   15 posts   15 people  5m"
    " ▸ comp                         12 groups   26 threads  165 posts  122 people  1m"
    " ▸ nostr                         2 groups    4 threads   16 posts   16 people  12m"
    " ▸ rec                           3 groups    4 threads   14 posts   14 people  1m"
    " ▸ sci                           3 groups    3 threads    9 posts    9 people  now"
    "   test.kremvax                            703 threads  865 posts  863 people  now"
    " ▸ Other clients                 3 groups")
  "Browse drawn from browse-tree.json at `kremvax-test--now', folded.")

(defmacro kremvax-test--at-now (&rest body)
  "Run BODY with the time at `kremvax-test--now'."
  (declare (indent 0) (debug t))
  `(cl-letf (((symbol-function 'float-time) (lambda (&rest _) kremvax-test--now)))
     ,@body))

(defun kremvax-test--browse (&optional name)
  "Draw Browse from test/json/NAME.json, or browse-tree.json, and go there."
  (set-buffer (get-buffer-create "*kremvax browse*"))
  (kremvax-browse-mode)
  (setq kremvax--browse (kremvax-test--parse (kremvax-test--json (or name "browse-tree"))))
  (kremvax-test--at-now
    (kremvax--browse-render))
  (goto-char (point-min)))

(defun kremvax-test--browse-find (name)
  "Go to the line of NAME in Browse."
  (goto-char (point-min))
  (let ((match (text-property-search-forward 'kremvax-browse-name name t)))
    (should match)
    (goto-char (prop-match-beginning match))))

(defun kremvax-test--browse-names ()
  "The names on the lines of Browse, and `other' for the Other clients line."
  (save-excursion
    (goto-char (point-min))
    (let ((names nil))
      (while (not (eobp))
        (let ((line (get-text-property (point) 'kremvax-browse-line)))
          (when line
            (push (if (consp line) (cdr line) line) names)))
        (forward-line 1))
      (nreverse names))))

(defun kremvax-test--open-browse ()
  "Open Browse, with the stand-in answering its commands.
The first `browse' prints the store before any scan, the scan prints
the first scan, and every `browse' after it prints browse-tree.json.
The scan takes 0.3 seconds."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "browse.once" (kremvax-test--json "browse-subscribed-only"))
  (kremvax-test--reply "browse" (kremvax-test--json "browse-tree"))
  (kremvax-test--reply "browse---scan" (kremvax-test--json "browse-scan") nil nil 0.3)
  (kremvax-test--messages (kremvax-browse)))

(ert-deftest kremvax-test-browse-keys ()
  (should (eq (keymap-lookup kremvax-groups-mode-map "B") #'kremvax-browse))
  (dolist (key '("RET" "SPC"))
    (should (eq (keymap-lookup kremvax-browse-mode-map key) #'kremvax-browse-open)))
  (should (eq (keymap-lookup kremvax-browse-mode-map "TAB") #'kremvax-browse-toggle))
  (should (eq (keymap-lookup kremvax-browse-mode-map "u") #'kremvax-browse-toggle-subscription))
  (should (eq (keymap-lookup kremvax-browse-mode-map "S") #'kremvax-browse-scan))
  (should (eq (keymap-lookup kremvax-browse-mode-map "g") #'kremvax-sync))
  (should (eq (keymap-lookup kremvax-browse-mode-map "q") #'kremvax-browse-quit))
  (let ((help (documentation 'kremvax-browse-mode)))
    (should (string-search "TAB folds and unfolds the branch on this line.  RET looks into" help))
    (should (string-search "u subscribes" help))
    (should (string-search "S scans again, and with a prefix argument, C-u S, only" help)))
  (should (string-search "B browses every group seen on your relays"
                         (documentation 'kremvax-groups-mode))))

(ert-deftest kremvax-test-browse-tree ()
  (kremvax-test--with-stand-in
    (kremvax-test--browse)
    (should (equal (kremvax-test--lines) kremvax-test--browse-folded))
    (should (equal (kremvax--browse-header)
                   " Groups on your relays · last 30 days · not scanned yet"))
    ;; One name above another adds nothing, as in Kremvax: alt and
    ;; alt.folklore are left out.
    (kremvax-test--browse-find "alt.folklore.computers")
    (should (equal (kremvax--group-at-point) "alt.folklore.computers"))
    (kremvax-test--browse-find "comp")
    (should-not (kremvax--group-at-point))))

(ert-deftest kremvax-test-browse-unfold ()
  (kremvax-test--with-stand-in
    (kremvax-test--browse)
    (kremvax-test--browse-find "comp")
    (kremvax-test--at-now (kremvax-browse-toggle))
    (should (equal (get-text-property (point) 'kremvax-browse-name) "comp"))
    (should (equal (seq-take (kremvax-test--lines) 7)
                   '("   alt.folklore.computers                    2 threads   15 posts   15 people  5m"
                     " ▾ comp                         12 groups   26 threads  165 posts  122 people  1m"
                     "     comp.editors                             1 thread    7 posts    7 people  25m"
                     "     comp.emacs                               1 thread    4 posts    4 people  14m"
                     "   ▸ comp.lang                   7 groups   18 threads  126 posts   94 people  2m"
                     "   ▸ comp.os                     2 groups    5 threads   22 posts   20 people  3m"
                     "     comp.programming.literate                1 thread    6 posts    6 people  1m")))
    ;; comp.lang is a group and a branch: TAB unfolds it, and the
    ;; group you follow says so.
    (kremvax-test--browse-find "comp.lang")
    (should (equal (kremvax--group-at-point) "comp.lang"))
    (kremvax-test--at-now (kremvax-browse-toggle))
    (kremvax-test--browse-find "comp.lang.lisp")
    (should (equal (buffer-substring (line-beginning-position) (line-end-position))
                   "       comp.lang.lisp                       11 threads   76 posts   57 people  2m  subscribed"))
    (should (eq (get-text-property (- (line-end-position) 1) 'face) 'kremvax-subscribed))
    (let ((err (should-error (kremvax-browse-toggle) :type 'user-error)))
      (should (equal (cadr err) "No groups under comp.lang.lisp")))
    ;; RET on a line that is only a branch folds it.
    (kremvax-test--browse-find "comp")
    (kremvax-test--at-now (kremvax-browse-open))
    (should (equal (kremvax-test--lines) kremvax-test--browse-folded))
    (should (equal (get-text-property (point) 'kremvax-browse-name) "comp"))
    ;; Unfolding comp again shows comp.lang as it was left.
    (kremvax-browse-toggle)
    (should (member "comp.lang.lisp" (kremvax-test--browse-names)))))

(ert-deftest kremvax-test-browse-other-clients ()
  (kremvax-test--with-stand-in
    (kremvax-test--browse)
    (goto-char (point-max))
    (forward-line -1)
    (kremvax-test--at-now (kremvax-browse-open))
    (should (equal (last (kremvax-test--lines) 5)
                   '(" ▾ Other clients                 3 groups"
                     "   Groups with posts only from other Nostr clients:"
                     "     asknostr                                2 threads    3 posts    3 people  23h"
                     "     foodstr                                  1 thread     1 post    1 person  4d"
                     "     xmr                                      1 thread     1 post    1 person  2d")))
    (kremvax-browse-next)
    (should (equal (kremvax--group-at-point) "asknostr"))
    (kremvax-browse-previous)
    (should (eq (get-text-property (point) 'kremvax-browse-line) 'other))
    (goto-char (point-max))
    (forward-line -1)
    (should (equal (kremvax-test--messages (kremvax-browse-next)) '("No more groups")))
    (goto-char (point-min))
    (should (equal (kremvax-test--messages (kremvax-browse-previous))
                   '("No earlier groups")))))

(ert-deftest kremvax-test-browse-empty ()
  (kremvax-test--with-stand-in
    (kremvax-test--browse "browse-empty")
    (should (equal (buffer-string) "\nNo groups seen yet.  S scans your relays for some.\n"))
    (let ((err (should-error (kremvax-browse-open) :type 'user-error)))
      (should (equal (cadr err) "No group on this line")))))

(ert-deftest kremvax-test-browse-no-posts-yet ()
  (kremvax-test--with-stand-in
    (kremvax-test--browse "browse-subscribed-only")
    (should (equal (kremvax-test--lines)
                   '("   comp.lang.lisp    0 threads  0 posts  0 people  subscribed")))))

(ert-deftest kremvax-test-browse-scans-once ()
  (kremvax-test--with-stand-in
    (should (equal (kremvax-test--open-browse) '("Scanning your relays...")))
    (should (eq (window-buffer) (get-buffer "*kremvax browse*")))
    (set-buffer "*kremvax browse*")
    (should (kremvax--scanning-p))
    (should (equal (kremvax--mode-line) "[scan]"))
    (should (equal (kremvax--browse-header)
                   " Groups on your relays · last 30 days · scanning..."))
    (should (equal (kremvax-test--browse-names) '("comp.lang.lisp")))
    ;; Reading works during the scan.
    (kremvax-test--reply "threads" (kremvax-test--json "threads"))
    (kremvax-threads "comp.lang.lisp")
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))
    (should (kremvax--scanning-p))
    (should (equal (kremvax-test--messages (kremvax-test--wait-for-sync))
                   '("Scanned your relays: 1782 new posts or profiles")))
    (should (string-match-p "\\`scanned [0-9][0-9]:[0-9][0-9]\\'" kremvax--scan-status))
    (should (equal (kremvax--mode-line) ""))
    ;; Every buffer redrew, and Browse shows what the scan found.
    (should (equal (seq-take (kremvax-test--calls) 4)
                   '("--json version" "--json browse" "--json browse --scan"
                     "--json threads comp.lang.lisp")))
    (should (equal (sort (nthcdr 4 (kremvax-test--calls)) #'string<)
                   '("--json browse" "--json threads comp.lang.lisp")))
    (with-current-buffer "*kremvax browse*"
      (should (member "test.kremvax" (kremvax-test--browse-names)))
      (should (string-match-p " · scanned [0-9][0-9]:[0-9][0-9]\\'" (kremvax--browse-header))))
    ;; The next time, it doesn't scan.
    (should-not (kremvax-test--messages (kremvax-browse)))
    (should-not (kremvax--scanning-p))
    (should (equal (car (last (kremvax-test--calls))) "--json browse"))
    ;; Another home is scanned for once too.
    (let ((kremvax-home "/tmp/kremvax-test/bob"))
      (should (equal (kremvax-test--messages (kremvax-browse))
                     '("Scanning your relays..."))))))

(ert-deftest kremvax-test-browse-looking-for-groups ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "browse" (kremvax-test--json "browse-empty"))
    (kremvax-test--reply "browse---scan" (kremvax-test--json "browse-empty") nil nil 0.3)
    (kremvax-browse)
    (with-current-buffer "*kremvax browse*"
      (should (equal (buffer-string) "\nLooking for groups on your relays...\n"))
      (should (equal (kremvax-test--messages (kremvax-test--wait-for-sync))
                     '("Scanned your relays: nothing new")))
      (should (equal (buffer-string)
                     "\nNo groups seen yet.  S scans your relays for some.\n")))))

(ert-deftest kremvax-test-browse-scan-unreached ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "browse" (kremvax-test--json "browse-empty"))
    (kremvax-test--reply "browse---scan" (kremvax-test--json "browse-unreached") 1)
    (should (equal (kremvax-test--messages
                     (kremvax-browse)
                     (kremvax-test--wait-for-sync))
                   '("Scanning your relays..."
                     "Scan failed: No relay could be reached: ws://127.0.0.1:7802 (could not connect: Connection refused (os error 111))")))
    (should (string-match-p "\\`scan failed [0-9][0-9]:[0-9][0-9]\\'" kremvax--scan-status))
    (with-current-buffer "*kremvax browse*"
      (should (equal (buffer-string)
                     "\nNo groups seen yet.  S scans your relays for some.\n")))))

(ert-deftest kremvax-test-scan-summary ()
  (cl-flet ((scan (name) (alist-get 'scan (kremvax-test--parse (kremvax-test--json name)))))
    (should (equal (kremvax--scan-summary nil (scan "browse-scan"))
                   "Scanned your relays: 1782 new posts or profiles"))
    (should (equal (kremvax--scan-summary "comp" (scan "browse-prefix-scan"))
                   "Scanned your relays for comp: nothing new"))
    (should (equal (kremvax--scan-summary "sci" (scan "browse-scan-partial"))
                   (concat "Scanned your relays for sci: 17 new posts or profiles; "
                           "1 relay not reached: ws://127.0.0.1:7802 "
                           "(could not connect: Connection refused (os error 111))")))
    (should (equal (kremvax--scan-summary
                    nil (kremvax-test--parse
                         "{\"relays\":[{\"url\":\"wss://one\",\"connected\":true,\"new\":1}]}"))
                   "Scanned your relays: 1 new post or profile"))))

(ert-deftest kremvax-test-browse-scan-branch ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "browse" (kremvax-test--json "browse-tree"))
    (kremvax-test--reply "browse-comp.lang" (kremvax-test--json "browse-prefix-scan") nil nil 0.3)
    (kremvax-test--browse)
    (kremvax-test--browse-find "comp")
    (kremvax-browse-toggle)
    (kremvax-test--browse-find "comp.lang")
    (should (equal (kremvax-test--messages
                     (let ((current-prefix-arg '(4)))
                       (call-interactively #'kremvax-browse-scan)))
                   '("Scanning your relays for comp.lang...")))
    (should (equal (kremvax--browse-header)
                   " Groups on your relays · last 30 days · scanning comp.lang..."))
    (should (equal (kremvax-test--messages (kremvax-test--wait-for-sync))
                   '("Scanned your relays for comp.lang: nothing new")))
    ;; Browse is read again whole, not from the branch the scan printed.
    (should (equal (kremvax-test--calls)
                   '("--json version" "--json browse comp.lang --scan" "--json browse")))
    (should (equal (get-text-property (point) 'kremvax-browse-name) "comp.lang"))
    ;; The Other clients line is no branch to scan by itself.
    (goto-char (point-max))
    (forward-line -1)
    (let ((err (should-error (let ((current-prefix-arg '(4)))
                               (call-interactively #'kremvax-browse-scan))
                             :type 'user-error)))
      (should (equal (cadr err) "No group or branch on this line to scan")))
    ;; Without a prefix argument, S scans everything.
    (kremvax-test--reply "browse---scan" (kremvax-test--json "browse-scan"))
    (should (equal (kremvax-test--messages
                     (call-interactively #'kremvax-browse-scan)
                     (kremvax-test--wait-for-sync))
                   '("Scanning your relays..."
                     "Scanned your relays: 1782 new posts or profiles")))
    (should (equal (last (kremvax-test--calls) 2) '("--json browse --scan" "--json browse")))))

(ert-deftest kremvax-test-browse-scan-waits-for-sync ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync") nil nil 0.3)
    (kremvax-test--reply "browse" (kremvax-test--json "browse-tree"))
    (kremvax-test--reply "browse---scan" (kremvax-test--json "browse-scan"))
    (kremvax-sync)
    (should (equal (kremvax-test--messages (kremvax-browse))
                   '("Scanning your relays when the sync running now ends")))
    (with-current-buffer "*kremvax browse*"
      (should (equal (kremvax--mode-line) "[sync]"))
      (should (equal (kremvax--browse-header)
                     " Groups on your relays · last 30 days · scan waiting for the sync")))
    (should (equal (kremvax-test--messages (kremvax-test--wait-for-sync))
                   '("Synced: 5 new posts" "Scanned your relays: 1782 new posts or profiles")))
    (should (equal (kremvax-test--calls)
                   '("--json version" "--json sync" "--json browse" "--json browse"
                     "--json browse --scan" "--json browse")))))

(ert-deftest kremvax-test-sync-waits-for-scan ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-browse)
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (should (equal (kremvax-test--messages (kremvax-sync))
                   '("Kremvax is scanning; the sync starts when the scan ends")))
    (should (equal (kremvax-test--messages (kremvax-sync "Posted \"Hi\" in comp.lang.lisp"))
                   '("Posted \"Hi\" in comp.lang.lisp; that starts when the scan running now ends")))
    (should (equal (kremvax-test--messages (kremvax-browse-scan))
                   '("Kremvax is already scanning your relays")))
    (should (equal (kremvax-test--messages (kremvax-test--wait-for-sync))
                   '("Scanned your relays: 1782 new posts or profiles" "Synced: 5 new posts")))
    (should (equal (seq-filter (lambda (call) (string-match-p "sync\\|scan" call))
                               (kremvax-test--calls))
                   '("--json browse --scan" "--json sync")))))

(ert-deftest kremvax-test-browse-open-group-and-quit ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-browse)
    (kremvax-test--wait-for-sync)
    (kremvax-test--reply "threads" (kremvax-test--json "threads"))
    (with-current-buffer "*kremvax browse*"
      (kremvax-test--browse-find "alt.folklore.computers")
      (kremvax-browse-open))
    (should (eq (window-buffer) (get-buffer "*kremvax: alt.folklore.computers*")))
    (should (equal (car (last (kremvax-test--calls))) "--json threads alt.folklore.computers"))
    (with-current-buffer "*kremvax: alt.folklore.computers*"
      (kremvax-threads-quit))
    (should-not (get-buffer "*kremvax: alt.folklore.computers*"))
    (should (eq (window-buffer) (get-buffer "*kremvax browse*")))
    (with-current-buffer "*kremvax browse*"
      (should (equal (kremvax--group-at-point) "alt.folklore.computers"))
      (kremvax-browse-quit))
    (should-not (eq (window-buffer) (get-buffer "*kremvax browse*")))))

(ert-deftest kremvax-test-browse-subscribe ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-browse)
    (kremvax-test--wait-for-sync)
    (set-buffer "*kremvax browse*")
    (kremvax-test--reply "subscribe" "{\"group\":\"alt.folklore.computers\",\"changed\":true}")
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (kremvax-test--browse-find "alt.folklore.computers")
    (should (equal (kremvax-test--messages
                     (kremvax-browse-toggle-subscription)
                     (kremvax-test--wait-for-sync))
                   '("Subscribed to alt.folklore.computers; syncing to fetch its posts"
                     "Synced: 5 new posts")))
    (should (equal (last (kremvax-test--calls) 4)
                   '("--json subscribe alt.folklore.computers" "--json browse"
                     "--json sync" "--json browse")))
    ;; A group you follow: u asks, then unsubscribes.
    (kremvax-test--browse-find "comp")
    (kremvax-browse-toggle)
    (kremvax-test--browse-find "comp.lang")
    (kremvax-browse-toggle)
    (kremvax-test--browse-find "comp.lang.lisp")
    (kremvax-test--reply "unsubscribe" (kremvax-test--json "unsubscribe"))
    (kremvax-test--asking (list t)
      (kremvax-browse-toggle-subscription))
    (should (equal kremvax-test--questions '("Unsubscribe from comp.lang.lisp? ")))
    (should (equal (last (kremvax-test--calls) 2)
                   '("--json unsubscribe comp.lang.lisp" "--json browse")))
    ;; A branch is no group to subscribe to.
    (kremvax-test--browse-find "comp")
    (let ((err (should-error (kremvax-browse-toggle-subscription) :type 'user-error)))
      (should (equal (cadr err)
                     "comp is a branch, not a group: TAB shows the groups under it")))))

;;;; The People screen
;;
;; trusted.json and people-muted.json are People after playing the
;; showcase, the impersonator of Guy Steele, bad-vouch and chain: alice
;; trusts Guy Steele, Frankie, Avery and Ken Thompson, at trust depth
;; 3; she doesn't trust Rex, and she muted Sam Whitfield, Lena Novak and
;; June Adeyemi's thread.  The other replies were recorded in the same
;; home.  Tests that need People to change between two draws make up
;; `kremvax trusted' from the people in the recorded replies.

(defconst kremvax-test--people
  '("People you trust (✓), on your public trust list"
    "   Ken Thompson     npub1c8g38a…tkrd"
    "   Avery            npub19w6vft…8xlk"
    "   Frankie          npub1g478rf…t26q"
    "   Guy Steele       npub1cky0ha…u7gk"
    "Trusted through them, at trust depth 3 (✓ via)"
    "   Gerry Sussman    npub1e4l9h9…feh8  via Guy Steele"
    "   Hal Abelson      npub10fc9qt…jqvu  via Guy Steele"
    "   Mara Lindqvist   npub1tleve2…09xm  via Guy Steele"
    "   Gale             npub1yep2mk…vmll  via Frankie"
    "   Blake            npub1r2syly…qaqw  via Avery"
    "   Dennis Ritchie   npub14w35vw…anmy  via Ken Thompson"
    "   Brian Kernighan  npub156pal8…kww2  via Ken Thompson"
    "   Casey            npub1eca3gs…7yg3  via Avery → Blake"
    "People you don't trust (✗), kept on this machine"
    "   Rex              npub1skax40…2f6m"
    "Muted, kept on this machine"
    "   Sam Whitfield    npub1y9nxz2…zyrl"
    "   Lena Novak       npub1fetapj…ew9m"
    "   \"Which Common Lisp for a new project?\" in comp.lang.lisp")
  "People drawn from trusted.json and people-muted.json, blank lines left out.")

(defconst kremvax-test--no-mutes "{\"authors\":[],\"threads\":[]}"
  "What `kremvax muted' prints when nothing is muted.")

(defun kremvax-test--you-replies ()
  "Have the stand-in answer what People's You section asks: carol's."
  (kremvax-test--reply "whoami" (kremvax-test--json "whoami"))
  (kremvax-test--reply "profile" (kremvax-test--json "profile"))
  (kremvax-test--reply "relays" (kremvax-test--json "relays")))

(defun kremvax-test--open-people (&optional trusted muted)
  "Open People, drawn from TRUSTED and MUTED, or the recorded ones.
TRUSTED and MUTED are what `kremvax trusted' and `kremvax muted' print.
The You section is carol's."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "trusted" (or trusted (kremvax-test--json "trusted")))
  (kremvax-test--reply "muted" (or muted (kremvax-test--json "people-muted")))
  (kremvax-test--you-replies)
  (kremvax-people)
  (set-buffer "*kremvax people*"))

(defun kremvax-test--people-lines ()
  "The lines of People after the You section."
  (seq-drop-while (lambda (line) (not (string-prefix-p "People you trust" line)))
                  (kremvax-test--lines)))

(defun kremvax-test--person (name)
  "The person in the recorded reply NAME, a change to trust or mutes, as JSON."
  (let ((json (kremvax-test--json name)))
    (should (string-match "\\`{\"\\(?:person\\|author\\)\":\\({.*}\\),\"changed\"" json))
    (match-string 1 json)))

(defun kremvax-test--trusted (depth trusted through &optional distrusted)
  "What `kremvax trusted' prints at DEPTH, made up from people in JSON.
TRUSTED, THROUGH and DISTRUSTED are lists of people: the people
trusted, trusted through others, and not trusted."
  (format "{\"depth\":%d,\"trusted\":[%s],\"distrusted\":[%s],\"through_others\":[%s]}"
          depth
          (mapconcat (lambda (person) (format "{\"person\":%s,\"trusted_at\":1797625711}" person))
                     trusted ",")
          (mapconcat (lambda (person) (format "{\"person\":%s,\"distrusted_at\":1797625787}" person))
                     distrusted ",")
          (string-join through ",")))

(defun kremvax-test--people-line ()
  "The part of People and the key of the person or thread on this line."
  (get-text-property (line-beginning-position) 'kremvax-people-line))

(ert-deftest kremvax-test-people-keys ()
  (should (eq (keymap-lookup kremvax-groups-mode-map "T") #'kremvax-people))
  ;; The mode's map gets its parent, which has q, when the mode first runs.
  (with-temp-buffer (kremvax-people-mode))
  (dolist (binding '(("t" . kremvax-trust-author) ("x" . kremvax-distrust-author)
                     ("m" . kremvax-mute-author) ("M" . kremvax-mute-thread)
                     ("T" . kremvax-trust) ("+" . kremvax-trust-deeper)
                     ("-" . kremvax-trust-shallower) ("RET" . kremvax-people-open)
                     ("n" . kremvax-people-next) ("p" . kremvax-people-previous)
                     ("W" . kremvax-people-copy-npub) ("g" . kremvax-sync)
                     ("q" . quit-window)))
    (should (eq (keymap-lookup kremvax-people-mode-map (car binding)) (cdr binding))))
  (let ((help (documentation 'kremvax-people-mode)))
    (should (string-search "line as they do on a post: t trusts them, or stops trusting them, x marks" help))
    (should (string-search "m unmutes a person, and\nM a thread.  T trusts someone by the npub they gave you, or by name.\n+ and - change the trust depth" help)))
  (should (string-search "T shows the people you trust, and what you muted"
                         (documentation 'kremvax-groups-mode)))
  (dolist (command '(kremvax-trust-author kremvax-distrust-author kremvax-mute-author))
    (should (string-search "in People, the person on this line" (documentation command))))
  (should (string-search "In People, that is the thread on this line"
                         (documentation 'kremvax-mute-thread))))

(ert-deftest kremvax-test-people ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (should (derived-mode-p 'kremvax-people-mode))
    (should (eq (window-buffer) (current-buffer)))
    (should (equal (kremvax-test--people-lines) kremvax-test--people))
    (should (equal (kremvax--people-header) " People · trust depth 3: + and - change it"))
    (should (equal (kremvax-test--calls)
                   '("--json version" "--json trusted" "--json muted"
                     "--json whoami" "--json profile" "--json relays")))
    ;; Point starts on the first person.
    (should (looking-at-p "   Ken Thompson"))
    (should (eq (get-text-property (point-min) 'face) 'kremvax-header))
    (kremvax-test--find "People you trust")
    (should (eq (get-text-property (point) 'face) 'kremvax-header))
    (kremvax-test--find "Mara")
    (should (equal (kremvax-test--people-line)
                   '(through . "5ff2ccab57ce520600beb601e21c83bb5c044f652a945e073f280cecc60879a3")))
    (kremvax-test--find "Rex")
    (should (eq (car (kremvax-test--people-line)) 'distrusted))
    (kremvax-test--find "Which Common Lisp")
    (should (equal (kremvax-test--people-line)
                   '(thread . "1548402f7f0f5533328baf278a886a9d91dbeb13afcec6014960a020e8c3e924")))))

(ert-deftest kremvax-test-people-empty ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people "{\"depth\":2,\"trusted\":[],\"distrusted\":[],\"through_others\":[]}"
                               kremvax-test--no-mutes)
    (should (equal (kremvax-test--people-lines)
                   '("People you trust (✓), on your public trust list"
                     "   Nobody yet.  t on a post trusts its author, and T here trusts someone by the npub they gave you."
                     "Trusted through them, at trust depth 2 (✓ via)"
                     "   Nobody."
                     "People you don't trust (✗), kept on this machine"
                     "   Nobody.  x on someone here or on a post marks them as someone you don't trust."
                     "Muted, kept on this machine"
                     "   Nothing.  m on a post mutes its author, and M its thread.")))
    (should (bobp))
    (should-not (kremvax-test--people-line))
    (let ((err (should-error (kremvax-trust-author) :type 'user-error)))
      (should (equal (cadr err) "No one on this line")))))

(ert-deftest kremvax-test-people-through-nobody ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people (kremvax-test--json "trusted-depth-1") kremvax-test--no-mutes)
    (should (equal (seq-take (kremvax-test--people-lines) 6)
                   '("People you trust (✓), on your public trust list"
                     "   Avery       npub19w6vft…8xlk"
                     "   Frankie     npub1g478rf…t26q"
                     "   Guy Steele  npub1cky0ha…u7gk"
                     "Trusted through them, at trust depth 1 (✓ via)"
                     "   Nobody at trust depth 1.  + spreads your trust to the people they trust.")))
    (kremvax-test--reply "trusted" (kremvax-test--trusted 2 (list (kremvax-test--person "trust")) nil))
    (revert-buffer)
    (should (member "   Nobody yet: their trust lists come with each sync (g)." (kremvax-test--people-lines)))))

(ert-deftest kremvax-test-people-muted ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people
     (kremvax-test--trusted 2 nil nil)
     (format "{\"authors\":[{\"author\":%s,\"muted_at\":1797625787},{\"author\":%s,\"muted_at\":1797625787}],\"threads\":[{\"id\":\"abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789\",\"group\":null,\"subject\":null,\"muted_at\":1797625787}]}"
             (kremvax-test--person "untrust-copy") (kremvax-test--person "undistrust-rex")))
    (should (equal (last (kremvax-test--people-lines) 4)
                   '("Muted, kept on this machine"
                     "   Guy Steele !  npub1pdcrgf…j22a"
                     "   Rex           npub1skax40…2f6m  ✓ via Frankie"
                     "   A thread not stored here (abcdef01)")))
    (kremvax-test--find "Guy Steele !")
    (search-forward "!")
    (should (eq (get-text-property (1- (point)) 'face) 'kremvax-namesake))
    (should (equal (get-text-property (1- (point)) 'help-echo)
                   "Not the Guy Steele you trust: the same name, another key"))))

(ert-deftest kremvax-test-people-moving ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (goto-char (point-min))
    (kremvax-people-previous)
    (should (bobp))
    (should (equal (kremvax-test--messages (kremvax-people-previous))
                   '("No earlier people or threads")))
    (dotimes (_ 4) (kremvax-people-next))
    (should (looking-at-p "   Guy Steele"))
    (kremvax-people-next)
    (should (looking-at-p "   Gerry Sussman"))
    (goto-char (point-max))
    (kremvax-people-previous)
    (should (looking-at-p "   \"Which Common Lisp"))
    (should (equal (kremvax-test--messages (kremvax-people-next))
                   '("No more people or threads")))))

(ert-deftest kremvax-test-people-untrust ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--find "Guy Steele  ")
    (kremvax-test--asking (list nil)
      (kremvax-trust-author))
    (should (equal kremvax-test--questions '("Stop trusting Guy Steele (npub1cky0ha…u7gk)? ")))
    (should (= (length (kremvax-test--calls)) 6))
    (kremvax-test--reply "untrust" (kremvax-test--json "untrust-copy"))
    (should (equal (kremvax-test--asking (list t)
                     (kremvax-test--messages (kremvax-trust-author)))
                   '("You no longer trust Guy Steele; your trust list changes at the next sync (g)")))
    (should (equal (last (kremvax-test--calls) 6)
                   '("--json untrust npub1cky0haf6t7dlxe2uljmp4ale0p5tdlzvrw2rtswntte70r4j3essmpu7gk"
                     "--json trusted" "--json muted"
                     "--json whoami" "--json profile" "--json relays")))
    (should (looking-at-p "   Guy Steele  "))))

(ert-deftest kremvax-test-people-trust-through-others ()
  (kremvax-test--with-stand-in
    (let ((mara-via (kremvax-test--person "untrust-via"))
          (mara (kremvax-test--person "trust-via"))
          (kaz (kremvax-test--person "trust")))
      (kremvax-test--reply "trusted.once" (kremvax-test--trusted 2 (list kaz) (list mara-via)))
      (kremvax-test--open-people nil kremvax-test--no-mutes)
      (kremvax-test--reply "trusted" (kremvax-test--trusted 2 (list mara kaz) nil))
      (kremvax-test--find "Mara")
      (should (eq (car (kremvax-test--people-line)) 'through))
      (kremvax-test--reply "trust" (kremvax-test--json "trust-via"))
      (should (equal (kremvax-test--asking nil
                       (kremvax-test--messages (kremvax-trust-author)))
                     '("You trust Mara Lindqvist yourself now, not only through Guy Steele; your trust list goes out with the next sync (g)")))
      (should (member "--json trust npub1tleve26heefqvq97kcq7y8yrhdwqgnm99229upel9qxwe3sg0x3sm809xm"
                      (kremvax-test--calls)))
      ;; Point went with her, to the people you trust.
      (should (equal (kremvax-test--people-line)
                     '(trusted . "5ff2ccab57ce520600beb601e21c83bb5c044f652a945e073f280cecc60879a3")))
      (should (equal (seq-take (kremvax-test--people-lines) 3)
                     '("People you trust (✓), on your public trust list"
                       "   Mara Lindqvist  npub1tleve2…09xm"
                       "   Kaz Ito         npub1c6dr2m…afl2"))))))

(ert-deftest kremvax-test-people-distrust ()
  (kremvax-test--with-stand-in
    (let ((rex-via (kremvax-test--person "undistrust-rex"))
          (rex (kremvax-test--person "distrust-rex"))
          (kaz (kremvax-test--person "trust")))
      (kremvax-test--reply "trusted.once" (kremvax-test--trusted 2 (list kaz) (list rex-via)))
      (kremvax-test--open-people nil kremvax-test--no-mutes)
      (kremvax-test--reply "trusted" (kremvax-test--trusted 2 (list kaz) nil (list rex)))
      (kremvax-test--find "Rex")
      (kremvax-test--reply "distrust" (kremvax-test--json "distrust-rex"))
      (should (equal (kremvax-test--asking nil
                       (kremvax-test--messages (kremvax-distrust-author)))
                     '("You don't trust Rex: nobody's trust counts for them.  Kept on this machine; nothing was published")))
      (should (member "--json distrust npub1skax40qtnl8mtxr4nmxyn697j9rer039x4sc62uqy4gfwhlw4phq3e2f6m"
                      (kremvax-test--calls)))
      (should (eq (car (kremvax-test--people-line)) 'distrusted))
      (should (member "   Nobody yet: their trust lists come with each sync (g)." (kremvax-test--people-lines)))
      ;; x again undoes it, and he is trusted through Frankie again.
      (kremvax-test--reply "trusted" (kremvax-test--trusted 2 (list kaz) (list rex-via)))
      (kremvax-test--reply "undistrust" (kremvax-test--json "undistrust-rex"))
      (should (equal (kremvax-test--messages (kremvax-distrust-author))
                     '("You no longer mark Rex as someone you don't trust, and trust them through Frankie again")))
      (should (member "--json undistrust npub1skax40qtnl8mtxr4nmxyn697j9rer039x4sc62uqy4gfwhlw4phq3e2f6m"
                      (kremvax-test--calls)))
      (should (eq (car (kremvax-test--people-line)) 'through)))))

(ert-deftest kremvax-test-people-unmute ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--find "Sam Whitfield")
    (let ((err (should-error (kremvax-mute-thread) :type 'user-error)))
      (should (equal (cadr err) "No thread on this line")))
    (kremvax-test--reply "unmute-author" (kremvax-test--json "unmute-sam"))
    (should (equal (kremvax-test--messages (kremvax-mute-author))
                   '("Unmuted Sam Whitfield")))
    (should (member "--json unmute author npub1y9nxz2dl0z3kf9dxumtywp52utxgz3vl34l3yy0u07mgl6udyrxspfzyrl"
                    (kremvax-test--calls)))
    (kremvax-test--find "Which Common Lisp")
    (dolist (command (list #'kremvax-mute-author #'kremvax-trust-author #'kremvax-distrust-author))
      (let ((err (should-error (funcall command) :type 'user-error)))
        (should (equal (cadr err) "That's a thread you muted: M unmutes it"))))
    (kremvax-test--reply "unmute-thread" (kremvax-test--json "unmute-thread-june"))
    (should (equal (kremvax-test--messages (kremvax-mute-thread))
                   '("Unmuted the thread \"Which Common Lisp for a new project?\"")))
    (should (member "--json unmute thread 1548402f7f0f5533328baf278a886a9d91dbeb13afcec6014960a020e8c3e924"
                    (kremvax-test--calls)))))

(ert-deftest kremvax-test-people-mute-trusted ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--find "Frankie")
    (kremvax-test--reply "mute-author" (kremvax-test--json "mute-author"))
    (kremvax-mute-author)
    (should (member "--json mute author npub1g478rfv82m30qc9799c8d7czxgx9v8lkdvwpyttchhua7chy45equkt26q"
                    (kremvax-test--calls)))
    ;; On the line of someone muted, m unmutes them.
    (kremvax-test--find "Lena")
    (kremvax-test--reply "unmute-author" (kremvax-test--json "unmute-author"))
    (kremvax-mute-author)
    (should (member "--json unmute author npub1fetapj6a5asvrlazxn46ga88h23c3ef6ff64tz03whm2az30caksrnew9m"
                    (kremvax-test--calls)))))

(ert-deftest kremvax-test-people-trust-by-npub ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (goto-char (point-max))
    (kremvax-test--reply "trust" (kremvax-test--json "trust-npub"))
    (should (equal (kremvax-test--answering nil '("  npub1c8g38a3p8mzm27gc2urt0uj8e8hlqex9zxh4453x78ahmsmdvnaq5ftkrd ")
                     (kremvax-test--messages (call-interactively #'kremvax-trust)))
                   '("You trust npub1c8g38a…tkrd; your trust list goes out with the next sync (g), which fetches their profile too")))
    (should (member "--json trust npub1c8g38a3p8mzm27gc2urt0uj8e8hlqex9zxh4453x78ahmsmdvnaq5ftkrd"
                    (kremvax-test--calls)))
    ;; Point goes to them, among the people you trust.
    (should (looking-at-p "   Ken Thompson"))
    (should (= (window-point) (point)))
    (let ((err (should-error (kremvax-test--answering nil '("  ")
                               (call-interactively #'kremvax-trust))
                             :type 'user-error)))
      (should (equal (cadr err) "No one given")))))

(ert-deftest kremvax-test-people-trust-by-name ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--reply "trust" (kremvax-test--json "trust-name"))
    (should (equal (kremvax-test--messages (kremvax-trust "Kaz Ito"))
                   '("You trust Kaz Ito (npub1c6dr2m…afl2); your trust list goes out with the next sync (g)")))
    (kremvax-test--reply "trust" (kremvax-test--changed "trust-name"))
    (should (equal (kremvax-test--messages (kremvax-trust "Kaz Ito"))
                   '("You already trust Kaz Ito (npub1c6dr2m…afl2)")))
    ;; Someone you trust through others, or don't trust, as People knew them.
    (kremvax-test--reply "trust" (kremvax-test--json "trust-via"))
    (should (equal (kremvax-test--messages (kremvax-trust "Mara Lindqvist"))
                   '("You trust Mara Lindqvist (npub1tleve2…09xm) yourself now, not only through Guy Steele; your trust list goes out with the next sync (g)")))
    (kremvax-test--reply "trust" (string-replace "\"distrusted\":true" "\"distrusted\":false"
                                                 (string-replace "\"trusted\":false" "\"trusted\":true"
                                                                 (kremvax-test--json "distrust-rex"))))
    (should (equal (kremvax-test--messages (kremvax-trust "Rex"))
                   '("You trust Rex (npub1skax40…2f6m), and no longer mark them as someone you don't trust; your trust list goes out with the next sync (g)")))
    (kremvax-test--reply "trust" (kremvax-test--json "trust-name"))
    (kremvax-test--reply "trusted" (kremvax-test--json "trusted"))
    (kremvax-test--reply "muted" (format "{\"authors\":[{\"author\":%s,\"muted_at\":1797625787}],\"threads\":[]}"
                                         (kremvax-test--person "trust-name")))
    (revert-buffer)
    (should (equal (kremvax-test--messages (kremvax-trust "Kaz Ito"))
                   '("You trust Kaz Ito (npub1c6dr2m…afl2); your trust list goes out with the next sync (g).  You muted them, so their posts stay hidden")))))

(ert-deftest kremvax-test-people-several-people ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--reply "trust.once" (kremvax-test--json "several-people") 1)
    (kremvax-test--reply "trust" (kremvax-test--json "trust-copy"))
    (let* ((asked nil)
           (messages
            (cl-letf (((symbol-function 'completing-read)
                       (lambda (prompt collection &rest _)
                         (setq asked (list prompt collection
                                           (plist-get completion-extra-properties
                                                      :annotation-function)))
                         "npub1pdcrgf06v4d5xse8wqnrn3g4aykyfwx9a9ly4rl0syycffkjl47sdfj22a")))
              (kremvax-test--messages (kremvax-trust "Guy Steele")))))
      (should (equal (nth 0 asked)
                     "2 people are called Guy Steele, and anyone can copy a name: which key did they give you? "))
      (should (equal (nth 1 asked)
                     '("npub1pdcrgf06v4d5xse8wqnrn3g4aykyfwx9a9ly4rl0syycffkjl47sdfj22a"
                       "npub1cky0haf6t7dlxe2uljmp4ale0p5tdlzvrw2rtswntte70r4j3essmpu7gk")))
      (should (equal (mapcar (nth 2 asked) (nth 1 asked)) '("" "  you trust them")))
      (should (equal messages
                     (list (concat "You trust Guy Steele (npub1pdcrgf…j22a); your trust list goes out with the next sync (g)\n"
                                   "Careful: you also trust someone else called Guy Steele (npub1cky0ha…u7gk).  "
                                   "Anyone can copy a name: if npub1pdcrgf…j22a isn't the key they gave you, t undoes it")))))
    (should (equal (seq-filter (lambda (call) (string-prefix-p "--json trust " call))
                               (kremvax-test--calls))
                   '("--json trust Guy Steele"
                     "--json trust npub1pdcrgf06v4d5xse8wqnrn3g4aykyfwx9a9ly4rl0syycffkjl47sdfj22a")))
    ;; Choosing no one changes nothing.
    (kremvax-test--reply "trust.once" (kremvax-test--json "several-people") 1)
    (cl-letf (((symbol-function 'completing-read) (lambda (&rest _) "")))
      (let ((err (should-error (kremvax-trust "Guy Steele") :type 'user-error)))
        (should (equal (cadr err) "No one chosen"))))))

(ert-deftest kremvax-test-person-notes ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "trusted" (kremvax-test--json "trusted"))
    (kremvax-test--reply "muted" (format "{\"authors\":[{\"author\":%s,\"muted_at\":1797625787}],\"threads\":[]}"
                                         (kremvax-test--person "undistrust-rex")))
    ;; Without People, it asks Kremvax.
    (should (equal (kremvax--person-notes
                    '("npub1skax40qtnl8mtxr4nmxyn697j9rer039x4sc62uqy4gfwhlw4phq3e2f6m"
                      "npub1eca3gsnmm7yg3"
                      "npub1tleve26heefqvq97kcq7y8yrhdwqgnm99229upel9qxwe3sg0x3sm809xm"
                      "npub1g478rfv82m30qc9799c8d7czxgx9v8lkdvwpyttchhua7chy45equkt26q"))
                   '(("npub1skax40qtnl8mtxr4nmxyn697j9rer039x4sc62uqy4gfwhlw4phq3e2f6m"
                      . "you don't trust them, you muted them")
                     ("npub1tleve26heefqvq97kcq7y8yrhdwqgnm99229upel9qxwe3sg0x3sm809xm"
                      . "you trust them through Guy Steele")
                     ("npub1g478rfv82m30qc9799c8d7czxgx9v8lkdvwpyttchhua7chy45equkt26q"
                      . "you trust them"))))
    (should (equal (kremvax-test--calls) '("--json trusted" "--json muted")))))

(ert-deftest kremvax-test-people-not-a-person ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--reply "trust" (kremvax-test--json "not-a-person") 1)
    (let ((err (should-error (kremvax-trust "Nobody Here") :type 'user-error)))
      (should (equal (cadr err)
                     "kremvax: Nobody Here is not a public key (npub1...), a post in the local store, or the name of anyone whose profile is stored here")))))

(ert-deftest kremvax-test-trust-depth ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--reply "trust-depth" (kremvax-test--json "trust-depth"))
    (kremvax-test--reply "trust-depth-3" (kremvax-test--json "trust-depth-3"))
    (should (equal (kremvax-test--messages (kremvax-trust-deeper))
                   '("Trust depth 3: you trust the people on your trust list, the people they trust, and the people those trust; trust lists not fetched yet come with the next sync (g)")))
    (should (equal (last (kremvax-test--calls) 7)
                   '("--json trust-depth" "--json trust-depth 3" "--json trusted" "--json muted"
                     "--json whoami" "--json profile" "--json relays")))
    (kremvax-test--reply "trust-depth-1" (kremvax-test--json "trust-depth-1"))
    (should (equal (kremvax-test--messages (kremvax-trust-shallower))
                   '("Trust depth 1: you trust only the people on your trust list")))
    (should (member "--json trust-depth 1" (kremvax-test--calls)))
    ;; At either end, nothing changes.
    (kremvax-test--reply "trust-depth" (kremvax-test--changed "trust-depth-3"))
    (let ((calls (length (kremvax-test--calls))))
      (should (equal (kremvax-test--messages (kremvax-trust-deeper))
                     '("The trust depth is already 3, the most it goes: you trust the people on your trust list, the people they trust, and the people those trust")))
      (kremvax-test--reply "trust-depth" (kremvax-test--changed "trust-depth-1"))
      (should (equal (kremvax-test--messages (kremvax-trust-shallower))
                     '("The trust depth is already 1, the least: you trust only the people on your trust list")))
      (should (equal (nthcdr calls (kremvax-test--calls))
                     '("--json trust-depth" "--json trust-depth"))))))

(ert-deftest kremvax-test-trust-depth-error ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--reply "trust-depth" "{\"depth\":3,\"max\":4,\"changed\":false}")
    (kremvax-test--reply "trust-depth-4" (kremvax-test--json "trust-depth-too-deep") 1)
    (let ((err (should-error (kremvax-trust-deeper) :type 'user-error)))
      (should (equal (cadr err) "kremvax: the trust depth goes from 1 to 3, not 4")))))

(ert-deftest kremvax-test-people-open-thread ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (let ((err (should-error (kremvax-people-open) :type 'user-error)))
      (should (equal (cadr err) "Only a thread you muted opens")))
    (kremvax-test--find "Which Common Lisp")
    (kremvax-test--reply "show" (kremvax-test--json "show"))
    (kremvax-people-open)
    (should (member "--json show 1548402f7f0f5533328baf278a886a9d91dbeb13afcec6014960a020e8c3e924"
                    (kremvax-test--calls)))
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (with-current-buffer "*kremvax thread*"
      (kremvax-thread-quit))
    (should (eq (window-buffer) (get-buffer "*kremvax people*")))))

(ert-deftest kremvax-test-people-copy-npub ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--find "Casey")
    (let ((kill-ring nil))
      (should (equal (kremvax-test--messages (kremvax-people-copy-npub))
                     '("Copied Casey's npub, npub1eca3gswm0tyvarlru0vfpvmhfqgjmlufm3gfhsaj04ak7xunh04s6q7yg3")))
      (should (equal (car kill-ring) "npub1eca3gswm0tyvarlru0vfpvmhfqgjmlufm3gfhsaj04ak7xunh04s6q7yg3")))
    (kremvax-test--find "Which Common Lisp")
    (should-error (kremvax-people-copy-npub) :type 'user-error)))

(ert-deftest kremvax-test-people-from-groups-and-back ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "trusted" (kremvax-test--json "trusted"))
    (kremvax-test--reply "muted" (kremvax-test--json "people-muted"))
    (kremvax-test--you-replies)
    (kremvax)
    (should (eq (window-buffer) (get-buffer "*kremvax*")))
    (execute-kbd-macro (kbd "T"))
    (should (eq (window-buffer) (get-buffer "*kremvax people*")))
    (execute-kbd-macro (kbd "q"))
    (should (eq (window-buffer) (get-buffer "*kremvax*")))))

(ert-deftest kremvax-test-people-redraws-with-the-others ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--find "Casey")
    (kremvax-test--reply "trusted" (string-replace "\"depth\":3" "\"depth\":2" (kremvax-test--json "trusted")))
    (kremvax--refresh-all)
    (should (equal (kremvax--people-header) " People · trust depth 2: + and - change it"))
    (should (looking-at-p "   Casey"))))

;;;; You, in People

(ert-deftest kremvax-test-people-you ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (should (equal (seq-take (kremvax-test--lines) 9)
                   (list "You"
                         "   Name         carol"
                         "   Public key   npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6"
                         "   Secret key   /home/carol/.local/share/kremvax/secret.key: keep a backup, and never share it"
                         "   Config       /home/carol/.config/kremvax/config.toml"
                         "   Relays       wss://nos.lol, wss://relay.primal.net"
                         (concat "   Kremvax      0.1.0-alpha.21, "
                                 (abbreviate-file-name kremvax-program))
                         (concat "   kremvax.el   " kremvax-version)
                         "People you trust (✓), on your public trust list")))
    ;; Point still starts on the first person, and n and p skip you.
    (should (looking-at-p "   Ken Thompson"))
    (kremvax-people-previous)
    (should (looking-at-p "   Ken Thompson"))
    (kremvax-test--find "Public key")
    (should-not (kremvax-test--people-line))
    (let ((kill-ring nil))
      (should (equal (kremvax-test--messages (kremvax-people-copy-npub))
                     '("Copied your npub, npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6")))
      (should (equal (car kill-ring)
                     "npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6")))
    (let ((err (should-error (kremvax-trust-author) :type 'user-error)))
      (should (equal (cadr err) "No one on this line")))
    (kremvax-test--find "Secret key")
    (should-error (kremvax-people-copy-npub) :type 'user-error)))

(ert-deftest kremvax-test-people-you-no-name-no-relays ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "whoami" (kremvax-test--json "whoami"))
    (kremvax-test--reply
     "profile"
     "{\"pubkey\":\"0582e57a\",\"npub\":\"npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6\",\"name\":null,\"display_name\":null,\"about\":null,\"picture\":null}")
    (kremvax-test--reply "relays" "{\"relays\":[]}")
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (kremvax-test--reply "trusted" (kremvax-test--json "trusted"))
    (kremvax-test--reply "muted" (kremvax-test--json "people-muted"))
    (kremvax-people)
    (set-buffer "*kremvax people*")
    (should (equal (seq-take (cdr (kremvax-test--lines)) 5)
                   '("   Name         none yet"
                     "   Public key   npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6"
                     "   Secret key   /home/carol/.local/share/kremvax/secret.key: keep a backup, and never share it"
                     "   Config       /home/carol/.config/kremvax/config.toml"
                     "   Relays       none yet: `kremvax relay add URL' in a terminal adds one")))))

(ert-deftest kremvax-test-people-you-redraws ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-people)
    (kremvax-test--find "Casey")
    (kremvax-test--reply "relays" "{\"relays\":[\"ws://127.0.0.1:7780\"]}")
    (revert-buffer)
    (should (member "   Relays       ws://127.0.0.1:7780" (kremvax-test--lines)))
    (should (looking-at-p "   Casey"))))

(ert-deftest kremvax-test-version ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" (kremvax-test--json "version"))
    (should (equal (kremvax-test--messages (kremvax-version))
                   (list (format "kremvax.el %s, Kremvax 0.1.0-alpha.21, %s"
                                 kremvax-version (abbreviate-file-name kremvax-program)))))
    (should (equal (kremvax-test--calls) '("--json version")))))

(ert-deftest kremvax-test-version-no-program ()
  (let ((kremvax-program "kremvax-that-is-not-there")
        (kremvax--checked-program nil)
        (kremvax--version nil)
        (text-quoting-style 'grave))
    (should (string-match-p
             (concat "\\`kremvax\\.el " (regexp-quote kremvax-version)
                     "\\.  Can't find the `kremvax-that-is-not-there' program")
             (car (kremvax-test--messages (kremvax-version)))))))

(ert-deftest kremvax-test-version-is-the-version-line ()
  (require 'lisp-mnt)
  (should (stringp kremvax-version))
  (should (equal kremvax-version (lm-version (locate-library "kremvax.el")))))

;;;; A sync every few minutes

(defmacro kremvax-test--idle (seconds &rest body)
  "Run BODY as if no key had been pressed for SECONDS, or nil for just now.
Batch Emacs is never idle."
  (declare (indent 1) (debug t))
  `(cl-letf (((symbol-function 'current-idle-time)
              (lambda () (and ,seconds (seconds-to-time ,seconds)))))
     ,@body))

(defun kremvax-test--timed-sync ()
  "Run the sync that the timer would start, and wait for it to end."
  ;; Without it, nothing would run.
  (should kremvax-sync-interval)
  (kremvax--timed-sync)
  (kremvax-test--wait-for-sync))

(defun kremvax-test--syncs ()
  "How many times the stand-in was asked to sync."
  (seq-count (lambda (call) (equal call "--json sync")) (kremvax-test--calls)))

(ert-deftest kremvax-test-timed-sync ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync-likes"))
    (let ((kremvax--minute 0.05)
          (kremvax-sync-interval 1)
          (deadline (+ (float-time) 10)))
      (should (equal (seq-take
                      (kremvax-test--messages
                        (kremvax-test--idle 5
                          (kremvax)
                          (should (timerp kremvax--sync-timer))
                          ;; It goes on by itself.
                          (while (and (< (kremvax-test--syncs) 3) (< (float-time) deadline))
                            (accept-process-output nil 0.02))
                          ;; Turned off, the timer set by then does nothing.
                          (setq kremvax-sync-interval nil)
                          (kremvax-test--wait-for-sync)
                          (let ((syncs (kremvax-test--syncs)))
                            (while (and kremvax--sync-timer (< (float-time) deadline))
                              (accept-process-output nil 0.02))
                            (should-not kremvax--sync-timer)
                            (should-not (kremvax--syncing-p))
                            (should (= syncs (kremvax-test--syncs))))))
                      2)
                     ;; Not a word about the posts, or the sync itself.
                     '("Kremvax: 1 new reply to you.  3 of your posts have new likes"
                       "Kremvax: 1 new reply to you.  3 of your posts have new likes"))))
    (should (string-prefix-p "synced " kremvax--sync-status))
    ;; The buffers were redrawn.
    (should (member "--json groups" (cdr (member "--json sync" (kremvax-test--calls)))))))

(ert-deftest kremvax-test-timed-sync-no-news ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (let ((kremvax-sync-interval 5))
      (kremvax)
      (kremvax-test--reply "groups" (string-replace "\"unread\":2" "\"unread\":7"
                                                    (kremvax-test--json "groups")))
      (should-not (kremvax-test--messages
                    (kremvax-test--idle 5 (kremvax-test--timed-sync))))
      ;; Only the numbers changed.
      (with-current-buffer "*kremvax*"
        (should (string-match-p "^ +7  comp\\.lang\\.lisp" (buffer-string)))))))

(ert-deftest kremvax-test-timed-sync-schedule ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (let ((delays nil)
          (run (symbol-function 'run-with-timer)))
      (cl-letf (((symbol-function 'run-with-timer)
                 (lambda (delay repeat function &rest args)
                   (when (eq function #'kremvax--timed-sync)
                     (push delay delays))
                   (apply run delay repeat function args))))
        ;; Off, unless you set it.
        (should-not (default-toplevel-value 'kremvax-sync-interval))
        (kremvax)
        (kremvax-sync)
        (kremvax-test--wait-for-sync)
        (should-not delays)
        ;; Set later, it starts at the next redraw.
        (let ((kremvax-sync-interval 5))
          (revert-buffer)
          (should (equal delays '(300)))
          ;; Another redraw doesn't put it off.
          (revert-buffer)
          (should (equal delays '(300)))
          ;; The end of any sync does.
          (let ((before kremvax--sync-timer))
            (kremvax-sync)
            (kremvax-test--wait-for-sync)
            (should (equal delays '(300 300)))
            (should-not (memq before timer-list)))
          ;; A minute is the least.
          (dolist (interval '(0 0.1 -3))
            (setq kremvax-sync-interval interval)
            (kremvax--sync-schedule)
            (should (equal (car delays) 60)))
          (dolist (interval '(nil "5" t))
            (setq kremvax-sync-interval interval)
            (kremvax--sync-schedule)
            (should-not kremvax--sync-timer)))))))

(ert-deftest kremvax-test-timed-sync-customize ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (unwind-protect
        (progn
          (funcall (get 'kremvax-sync-interval 'custom-set) 'kremvax-sync-interval 5)
          (should (equal (default-toplevel-value 'kremvax-sync-interval) 5)))
      (funcall (get 'kremvax-sync-interval 'custom-set) 'kremvax-sync-interval nil))
    (should-not (default-toplevel-value 'kremvax-sync-interval))))

(ert-deftest kremvax-test-timed-sync-fails ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply
     "sync"
     (concat "{\"error\":{\"kind\":\"unreached\",\"message\":\"no relay could be reached\","
             "\"relays\":[{\"url\":\"wss://one\",\"connected\":false,\"accepted\":0,\"new\":0,"
             "\"problems\":[\"could not connect\"]}]}}")
     1)
    (let ((kremvax-sync-interval 5))
      (kremvax)
      (setq kremvax--sync-timer nil)
      (should-not (kremvax-test--messages
                    (kremvax-test--idle 5 (kremvax-test--timed-sync))))
      (with-current-buffer "*kremvax*"
        (should (string-match-p " · sync failed [0-9][0-9]:[0-9][0-9]\\'" (kremvax--groups-header))))
      (with-current-buffer "*kremvax sync*"
        (should (string-match-p "^wss://one: not reached\n  could not connect" (buffer-string))))
      ;; It will try again.
      (should kremvax--sync-timer)
      ;; Any other failure says why there too.
      (kremvax-test--reply "sync" "" 101 "thread 'main' panicked at src/main.rs\n")
      (should-not (kremvax-test--messages
                    (kremvax-test--idle 5 (kremvax-test--timed-sync))))
      (with-current-buffer "*kremvax sync*"
        (should (string-match-p "^Failed: .*panicked" (buffer-string))))
      (let ((kremvax-program "kremvax-that-is-not-there"))
        (should-not (kremvax-test--messages (kremvax-test--timed-sync)))
        (with-current-buffer "*kremvax sync*"
          (should (string-match-p "^Failed: .*kremvax-that-is-not-there" (buffer-string)))))
      (should kremvax--sync-timer))))

(ert-deftest kremvax-test-timed-sync-waits-for-a-pause ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync-likes"))
    (kremvax)
    (let ((kremvax-sync-interval 5)
          (idle nil)
          (said '("Kremvax: 1 new reply to you.  3 of your posts have new likes")))
      (cl-letf (((symbol-function 'current-idle-time)
                 (lambda () (and idle (seconds-to-time idle)))))
        ;; You are typing.
        (should-not (kremvax-test--messages (kremvax-test--timed-sync)))
        (should (equal (car (last (kremvax-test--calls))) "--json sync"))
        (should (memq kremvax--pause-timer timer-idle-list))
        (setq idle 1)
        (should-not (kremvax-test--messages (kremvax--wait-for-pause)))
        ;; Another one ends before you pause, with the same news.
        (should-not (kremvax-test--messages (kremvax-test--timed-sync)))
        (should (= 2 (length kremvax--quiet-reports)))
        ;; You have stopped, but at a prompt.
        (setq idle 5)
        (let ((cursor-in-echo-area t))
          (should-not (kremvax-test--messages (kremvax--wait-for-pause))))
        (should (memq kremvax--pause-timer timer-list))
        (should (equal (kremvax-test--messages (kremvax--wait-for-pause)) said))
        (should-not kremvax--pause-timer)
        (should-not kremvax--quiet-reports)
        (should (equal (car (last (kremvax-test--calls))) "--json groups"))))))

(ert-deftest kremvax-test-prompting ()
  (should-not (kremvax--prompting-p))
  (let ((cursor-in-echo-area t))
    (should (kremvax--prompting-p)))
  (with-temp-buffer
    (setq-local isearch-mode " Isearch")
    ;; Another buffer than the one in the window doesn't count.
    (should-not (kremvax--prompting-p))
    (save-window-excursion
      (set-window-buffer nil (current-buffer))
      (should (kremvax--prompting-p)))))

(ert-deftest kremvax-test-timed-sync-and-a-thread ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (kremvax)
    (kremvax-test--open-thread "show")
    (let ((kremvax-sync-interval 5)
          (text (buffer-string))
          (unread (lambda (n)
                    (let ((json (kremvax-test--json "show")))
                      (dotimes (_ n)
                        (setq json (replace-regexp-in-string
                                    "\\`\\(\\(?:.\\|\n\\)*?\\)\"unread\":false"
                                    "\\1\"unread\":true" json)))
                      (kremvax-test--reply "show" json))))
          (shows (lambda ()
                   (seq-count (lambda (call)
                                (and (string-prefix-p "--json show" call)
                                     (not (string-suffix-p " --peek" call))))
                              (kremvax-test--calls)))))
      (should (= 1 (funcall shows)))
      (funcall unread 2)
      (should-not (kremvax-test--messages
                    (kremvax-test--idle 5 (kremvax-test--timed-sync))))
      ;; Nothing is marked read, so its new posts stay unread.
      (should (= 1 (funcall shows)))
      (should (equal (buffer-string) text))
      (should (string-prefix-p
               " comp.lang.lisp · 2 new posts here: g shows them · People you don't know"
               (kremvax--thread-header)))
      (funcall unread 1)
      (kremvax-test--idle 5 (kremvax-test--timed-sync))
      (should (string-match-p " · 1 new post here: g shows it · " (kremvax--thread-header)))
      ;; g shows it at once, before the sync ends, and even if that fails.
      (kremvax-test--reply "sync" "" 1 "no\n")
      (kremvax-sync)
      (should (= 2 (funcall shows)))
      (should-not (string-match-p "new post" (kremvax--thread-header)))
      (kremvax-test--wait-for-sync)
      ;; With nothing waiting, g only syncs.
      (funcall unread 0)
      (kremvax-sync)
      (should (= 2 (funcall shows))))))

(ert-deftest kremvax-test-thread-shown-again-counts-as-read ()
  ;; The groups buffer was redrawn before the thread, and said 1 unread.
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (kremvax-test--open-thread "show")
    (delete-file (expand-file-name "calls" kremvax-test--dir))
    (kremvax--refresh-all)
    (should (equal (mapcar (lambda (call) (substring call 0 11)) (kremvax-test--calls))
                   '("--json grou" "--json show")))
    (kremvax-test--reply "show" (kremvax-test--json "show-new"))
    (delete-file (expand-file-name "calls" kremvax-test--dir))
    (kremvax--refresh-all)
    (should (equal (mapcar (lambda (call) (substring call 0 11)) (kremvax-test--calls))
                   '("--json grou" "--json show" "--json grou")))))

(ert-deftest kremvax-test-timed-sync-and-you ()
  ;; Once you ask for a sync, the one running reports like any other.
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync") nil nil 0.3)
    (let ((kremvax-sync-interval 5))
      (kremvax)
      (kremvax--timed-sync)
      (should kremvax--sync-quiet)
      (should (equal (kremvax-test--messages
                       (kremvax-sync)
                       (kremvax-test--wait-for-sync))
                     '("Kremvax is already syncing" "Synced: 5 new posts")))
      ;; So does one that sends a like.
      (kremvax--timed-sync)
      (should (equal (kremvax-test--messages
                       (kremvax-sync "You like Bill Joy's post; syncing to send it")
                       (kremvax-test--wait-for-sync))
                     '("You like Bill Joy's post; syncing to send it; that starts when the sync running now ends"
                       "Synced: 5 new posts" "Synced: 5 new posts")))
      ;; The timer finds a sync running: that one will do.
      (let ((syncs (kremvax-test--syncs)))
        (kremvax-sync)
        (kremvax--timed-sync)
        (should-not kremvax--sync-again)
        (should-not kremvax--sync-quiet)
        (kremvax-test--wait-for-sync)
        (should (= (kremvax-test--syncs) (1+ syncs)))))))

(ert-deftest kremvax-test-timed-sync-waits-for-scan ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (kremvax-test--reply "browse---scan" (kremvax-test--json "browse-scan") nil nil 0.3)
    (let ((kremvax-sync-interval 5))
      (kremvax)
      (kremvax--scan nil)
      (should (equal (kremvax-test--messages
                       (kremvax-test--idle 5
                         (kremvax-test--timed-sync)))
                     '("Scanned your relays: 1782 new posts or profiles")))
      (should (= 1 (kremvax-test--syncs)))
      ;; Unless you ask for one meanwhile.
      (kremvax--scan nil)
      (kremvax--timed-sync)
      (should (eq kremvax--sync-again 'quiet))
      (should (member "Synced: 5 new posts"
                      (kremvax-test--messages
                        (kremvax-sync)
                        (kremvax-test--wait-for-sync)))))))

(ert-deftest kremvax-test-timed-sync-stops ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync-likes"))
    (let ((kremvax-sync-interval 5))
      (kremvax)
      ;; Out of sight, it goes on.
      (with-current-buffer "*kremvax*"
        (quit-window))
      (should (kremvax--open-p))
      (kremvax-test--idle nil (kremvax-test--timed-sync))
      (should (= 1 (kremvax-test--syncs)))
      ;; With no Kremvax buffer, it doesn't, nor does it say anything.
      (kill-buffer "*kremvax*")
      (should-not (kremvax-test--messages
                    (kremvax-test--idle 5 (kremvax--wait-for-pause))))
      (kremvax--timed-sync)
      (should-not (kremvax--syncing-p))
      (should-not kremvax--sync-timer)
      ;; Until you open one.
      (kremvax-replies)
      (should kremvax--sync-timer))))

;;;; A thread as a tree
;;
;; show-tree.json is a long thread with strangers collapsed.  Every post
;; is new but alice's own, which she deleted.  Hal Abelson is muted.  A
;; run of one stranger's post is below Gerry Sussman's, and a run of two
;; at the end, whose first post changes the subject.  A post is named
;; here by the first letters of its id:
;;
;;   9957 Mara Lindqvist, the first post
;;   afe2   Guy Steele
;;   f7ea     Mara Lindqvist
;;   cf42       Gerry Sussman
;;   279d         Kaz Ito, hidden
;;   f96c     Alan Kay
;;   956e       Guy Steele
;;   7918       alice, deleted
;;   072a   Hal Abelson, muted
;;   74e0     Mara Lindqvist
;;   e661   Priya Raman, hidden, "Reader macros"
;;   3323     Ines Kowalczyk, hidden

(defun kremvax-test--tree (&optional json more)
  "Open the thread recorded as JSON, or show-tree.json, as a tree.
MORE, a function, may set up more replies first."
  (setq kremvax-thread-view 'tree)
  (kremvax-test--reply "mark-read" (kremvax-test--json "mark-read"))
  (kremvax-test--open-thread (or json "show-tree") more))

(defun kremvax-test--short (id)
  "The first letters of ID, or nil."
  (and id (substring id 0 4)))

(defun kremvax-test--here ()
  "The post on the line point is on in the tree, and the post below it.
Each is the start of its id, or nil.  Point must be the same in the
window of the tree, and the post below the one that is drawn there."
  (with-current-buffer "*kremvax thread*"
    (dolist (window (get-buffer-window-list nil nil t))
      (should (= (window-point window) (point))))
    (let ((below (and (get-buffer "*kremvax post*")
                      (with-current-buffer "*kremvax post*"
                        (should (get-buffer-window))
                        (get-text-property (point-min) 'kremvax-post)))))
      (should (equal below kremvax--shown))
      (list (kremvax-test--short (get-text-property (line-beginning-position) 'kremvax-post))
            (kremvax-test--short below)))))

(defun kremvax-test--marked ()
  "The posts marked read, in order, by the start of their ids."
  (seq-keep (lambda (call)
              (and (string-prefix-p "--json mark-read " call)
                   (substring call 17 21)))
            (kremvax-test--calls)))

(defun kremvax-test--tree-dots ()
  "The posts with a dot in the tree, by the start of their ids."
  (with-current-buffer "*kremvax thread*"
    (save-excursion
      (goto-char (point-min))
      (let ((posts nil))
        (while (not (eobp))
          (when (looking-at-p " ●")
            (push (kremvax-test--short (get-text-property (point) 'kremvax-post)) posts))
          (forward-line 1))
        (nreverse posts)))))

(defun kremvax-test--tree-line (id)
  "Go to the line of the tree whose post has an id that begins with ID.
That is without showing the post, as with `next-line'."
  (set-buffer "*kremvax thread*")
  (goto-char (point-min))
  (while (not (string-prefix-p id (or (get-text-property (point) 'kremvax-post) "")))
    (should (zerop (forward-line 1)))
    (should-not (eobp)))
  (dolist (window (get-buffer-window-list nil nil t))
    (set-window-point window (point))))

(defmacro kremvax-test--in-post (&rest body)
  "Run BODY with the window of the post below the tree selected."
  (declare (indent 0) (debug t))
  `(progn
     (select-window (get-buffer-window "*kremvax post*"))
     (set-buffer "*kremvax post*")
     ,@body))

(ert-deftest kremvax-test-guides ()
  (should (equal (kremvax--guides '(0 1 2 3 2 1 2))
                 '("" "├─" "│ ├─" "│ │ └─" "│ └─" "└─" "  └─")))
  ;; The two posts at depth 2 answer different posts.
  (should (equal (kremvax--guides '(0 1 2 1 2)) '("" "├─" "│ └─" "└─" "  └─")))
  (should (equal (kremvax--guides '(0)) '("")))
  (should-not (kremvax--guides nil)))

(ert-deftest kremvax-test-tree ()
  (kremvax-test--with-stand-in
    (cl-letf* ((data (kremvax-test--parse (kremvax-test--json "show-tree")))
               (last (alist-get 'created_at (aref (alist-get 'posts data) 7)))
               ((symbol-function 'float-time) (lambda (&rest _) (+ last 300))))
      (kremvax-test--tree))
    (should (equal (kremvax--thread-header)
                   (concat " Macros vs. functions for DSLs · comp.lang.lisp"
                           " · People you don't know: collapsed")))
    (should truncate-lines)
    (should-not visual-line-mode)
    (should (equal
             (mapcar (lambda (line) (truncate-string-to-width line 58))
                     (kremvax-test--lines))
             '("   2d  Mara Lindqvist ✓  I'm building a small DSL for desc"
               " ● 2d  Guy Steele ✓      ├─Functions first, always. A macr"
               " ● 2d  Mara Lindqvist ✓  │ ├─That's the part I kept missin"
               " ● 1d  Gerry Sussman ✓   │ │ └─Exactly. And when you do te"
               "       1 post            │ │   └─from someone you don't kn"
               " ● 1d  Alan Kay          │ └─Counterpoint: with a lambda i"
               " ● 1d  Guy Steele ✓      │   ├─Fair, but the macro can kee"
               "   5m  alice             │   └─(deleted)"
               "   1d  Hal Abelson ✓     ├─muted"
               " ● 1d  Mara Lindqvist ✓  │ └─I hadn't thought of reading A"
               "       2 posts           └─from people you don't know: RET")))
    ;; Whom you trust someone through is in the tooltip.
    (search-forward "Lindqvist ✓")
    (should (equal (get-text-property (1- (point)) 'help-echo)
                   "Trusted through others: you → Guy Steele → Mara Lindqvist"))
    ;; The line of the post below is shaded, to the edge of the window.
    (let ((shaded (lambda (position)
                    (and (memq 'kremvax-shown (ensure-list (get-text-property position 'face)))
                         t))))
      (should (funcall shaded (line-end-position)))
      (should (funcall shaded (line-beginning-position)))
      (should-not (funcall shaded (1+ (line-end-position)))))
    ;; The post, at the left edge, in a mode with the same keys.
    (should (equal (kremvax-test--here) '("9957" "9957")))
    (with-current-buffer "*kremvax post*"
      (should (derived-mode-p 'kremvax-post-mode 'kremvax-thread-mode))
      (should (eq (keymap-lookup (current-local-map) "n") #'kremvax-thread-next-new))
      (should visual-line-mode)
      (should-not header-line-format)
      (should (string-match-p "\\`Mara Lindqvist ✓ via Guy Steele · [-0-9: ]+\nI'm building"
                              (buffer-string)))
      (should (equal (get-text-property (point-min) 'line-prefix) ""))
      (should (string-suffix-p "touching the macro.\n" (buffer-string))))))

(ert-deftest kremvax-test-tree-changed-subject ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-thread-toggle-all)
    (kremvax-test--tree-line "e661")
    (should (looking-at-p ".*Priya Raman  +└─Reader macros  Reader macros are a different"))
    (kremvax-thread-toggle)
    (with-current-buffer "*kremvax post*"
      (should (string-search "\nSubject: Reader macros (was: Macros vs. functions for DSLs)\n"
                             (buffer-string))))))

(ert-deftest kremvax-test-tree-words ()
  (let ((words (lambda (&rest post) (kremvax--tree-words post))))
    (should (equal (funcall words '(excerpt . "Hello, @nooga!")) "Hello, @nooga!"))
    (should (equal-including-properties
             (funcall words '(excerpt . "> Only a quote"))
             (propertize "> Only a quote" 'face 'kremvax-quote)))
    (should (equal (funcall words '(excerpt . nil)) "(deleted)"))
    (should (equal (funcall words '(excerpt . "Hidden") '(muted . t) '(new_subject . "Sub"))
                   "Sub  muted"))
    ;; Text from other people.
    (should (equal (funcall words '(excerpt . "a\u202eb\nc")) (kremvax--clean-line "a\u202eb\nc")))
    (should-not (string-search "\u202e" (funcall words '(excerpt . "a\u202eb"))))))

(ert-deftest kremvax-test-tree-reads-one-post ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (setq kremvax-thread-view 'tree)
    (kremvax-test--reply "mark-read" (kremvax-test--json "mark-read"))
    (kremvax-test--reply "show" (kremvax-test--json "show-tree"))
    (kremvax-thread-show "9957580a")
    (set-buffer "*kremvax thread*")
    ;; The post is marked read before the lists are drawn again.
    (should (equal (cdr (kremvax-test--calls))
                   '("--json threads comp.lang.lisp"
                     "--json show 9957580a --peek"
                     "--json mark-read 9957580ae43399c35a2ed5edc409c3428b105d35a15718c3cd8c8ad48b58148e"
                     "--json threads comp.lang.lisp")))
    (should (equal (kremvax-test--tree-dots)
                   '("afe2" "f7ea" "cf42" "f96c" "956e" "74e0")))
    ;; Moving point only moves point.
    (forward-line 3)
    (kremvax--thread-render)
    (should (equal (kremvax-test--marked) '("9957")))
    (kremvax-thread-toggle)
    (should (equal (kremvax-test--here) '("cf42" "cf42")))
    (should (equal (kremvax-test--marked) '("9957" "cf42")))
    (should (equal (kremvax-test--tree-dots) '("afe2" "f7ea" "f96c" "956e" "74e0")))
    ;; Once read, it isn't marked again.
    (kremvax-thread-previous-post)
    (kremvax-thread-next-post)
    (should (equal (kremvax-test--here) '("cf42" "cf42")))
    (should (equal (kremvax-test--marked) '("9957" "cf42" "f7ea")))
    (should (= 2 (seq-count (lambda (call) (equal call "--json threads comp.lang.lisp"))
                            (kremvax-test--calls))))))

(ert-deftest kremvax-test-tree-opens-at-the-first-new ()
  (let ((unread (lambda (&rest ids)
                  (json-serialize
                   (let ((data (json-parse-string (kremvax-test--json "show-tree")
                                                  :object-type 'alist)))
                     (seq-doseq (post (alist-get 'posts data))
                       (setf (alist-get 'unread post)
                             (if (member (kremvax-test--short (alist-get 'id post)) ids)
                                 t :false)))
                     data)
                   :false-object :false))))
    (dolist (case (list (cons (funcall unread "f96c" "956e") "f96c")
                        (cons (funcall unread) "9957")))
      (kremvax-test--with-stand-in
        (kremvax-test--tree nil (lambda () (kremvax-test--reply "show" (car case))))
        (should (equal (kremvax-test--here) (list (cdr case) (cdr case))))
        ;; Opened again, that one is read now.
        (kremvax-test--reply "show" (if (equal (cdr case) "f96c")
                                        (funcall unread "956e")
                                      (car case)))
        (kremvax-test--tree-line "74e0")
        (kremvax-thread-toggle)
        (kremvax-thread-show "9957580a")
        (should (equal (kremvax-test--here)
                       (if (equal (cdr case) "f96c") '("956e" "956e") '("9957" "9957"))))))))

(ert-deftest kremvax-test-tree-moving ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-thread-next-new)
    (kremvax-thread-next-new)
    (kremvax-thread-next-new)
    (should (equal (kremvax-test--here) '("cf42" "cf42")))
    ;; Over the folded line, and later over the muted post.
    (kremvax-thread-next-post)
    (should (equal (kremvax-test--here) '("f96c" "f96c")))
    (kremvax-thread-next-new)
    (kremvax-thread-next-post)
    (should (equal (kremvax-test--here) '("7918" "7918")))
    (kremvax-thread-next-post)
    (should (equal (kremvax-test--here) '("74e0" "74e0")))
    (should (equal (kremvax-test--messages (kremvax-thread-next-post)) '("No more posts")))
    (should (equal (kremvax-test--messages (kremvax-thread-next-new)) '("No more new posts")))
    (should (equal (kremvax-test--messages (kremvax-thread-previous-new))
                   '("No earlier new posts")))
    (should (equal (kremvax-test--here) '("74e0" "74e0")))
    ;; A muted parent stays folded, below too.
    (kremvax-thread-parent)
    (should (equal (kremvax-test--here) '("072a" "072a")))
    (with-current-buffer "*kremvax post*"
      (should (equal (buffer-string) "Hal Abelson · muted: RET shows it\n")))
    (should-not (member "072a" (kremvax-test--marked)))
    (kremvax-thread-parent)
    (should (equal (kremvax-test--here) '("9957" "9957")))
    (let ((err (should-error (kremvax-thread-parent) :type 'user-error)))
      (should (equal (cadr err) "This is the first post")))
    (should (equal (kremvax-test--messages (kremvax-thread-previous-post))
                   '("No earlier posts")))
    (should (equal (kremvax-test--marked)
                   '("9957" "afe2" "f7ea" "cf42" "f96c" "956e" "74e0")))
    (should-not (kremvax-test--tree-dots))))

(ert-deftest kremvax-test-tree-from-the-post ()
  ;; Its keys act on the tree, and you stay in its window.
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-test--in-post
      (kremvax-thread-next-new)
      (should (equal (kremvax-test--here) '("afe2" "afe2")))
      (should (eq (window-buffer) (get-buffer "*kremvax post*")))
      (goto-char (point-max))
      (set-window-point nil (point))
      (kremvax-thread-next-post)
      ;; The next post starts at its top.
      (should (= (point) (window-point) (point-min)))
      (should (= (window-start) (point-min)))
      (should (equal (kremvax-test--here) '("f7ea" "f7ea")))
      ;; They go on from the post you see, wherever point is in the tree.
      (kremvax-test--tree-line "74e0")
      (kremvax-test--in-post
        (kremvax-thread-parent))
      (should (equal (kremvax-test--here) '("afe2" "afe2")))
      (kremvax-test--in-post
        (kremvax-thread-toggle-all)
        (kremvax-thread-copy-id)
        (should (string-prefix-p "afe2" (car kill-ring)))
        (goto-char (point-max))
        (kremvax-thread-copy-npub)
        (should (equal (car kill-ring)
                       (alist-get 'npub (alist-get 'author (kremvax--post-at-point))))))
      (with-current-buffer "*kremvax thread*"
        (should kremvax--all)
        (should (= (length (kremvax-test--lines)) 12))))))

(ert-deftest kremvax-test-tree-folded ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-test--find "2 posts")
    (kremvax-thread-toggle)
    (should (looking-at-p " +2 posts +├─from people you don't know: RET hides them$"))
    (should (= (length (kremvax-test--lines)) 13))
    (should (equal (cadr (kremvax-test--here)) "9957"))
    ;; Shown, a hidden post is read, though it didn't count as unread.
    (kremvax-thread-next-post)
    (should (equal (kremvax-test--here) '("e661" "e661")))
    (should (equal (kremvax-test--marked) '("9957" "e661")))
    (kremvax-test--find "2 posts")
    (kremvax-thread-toggle)
    (should (looking-at-p " +2 posts +└─from people you don't know: RET shows them$"))
    (should (= (length (kremvax-test--lines)) 11))
    ;; What is shown stays below, without a line of its own.
    (with-current-buffer "*kremvax post*"
      (should (looking-at-p "Priya Raman · ")))
    ;; A muted post.
    (kremvax-test--tree-line "072a")
    (kremvax-thread-toggle)
    (should (equal (kremvax-test--here) '("072a" "072a")))
    (should (looking-at-p ".*├─muted$"))
    (with-current-buffer "*kremvax post*"
      (should (looking-at-p "Hal Abelson ✓ .* · muted: RET hides it$")))
    (should (equal (car (last (kremvax-test--marked))) "072a"))
    (kremvax-thread-toggle)
    (with-current-buffer "*kremvax post*"
      (should (equal (buffer-string) "Hal Abelson · muted: RET shows it\n")))
    ;; Also from there.
    (kremvax-test--in-post
      (kremvax-thread-toggle)
      (should (looking-at-p "Hal Abelson ✓ .* · muted: RET hides it$")))))

(ert-deftest kremvax-test-tree-older-quotes ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree "show-older-quotes")
    (kremvax-test--tree-line "894d")
    (let ((folded (lambda ()
                    (with-current-buffer "*kremvax post*"
                      (count-matches "RET shows them)" (point-min) (point-max))))))
      (kremvax-thread-toggle)
      (should (= (funcall folded) 2))
      ;; On the line of the post shown, RET opens them.
      (kremvax-thread-toggle)
      (should (= (funcall folded) 0))
      (kremvax-thread-toggle)
      (should (= (funcall folded) 2))
      (kremvax-test--in-post
        (goto-char (point-min))
        (search-forward "(older quotes")
        (kremvax-thread-toggle))
      (should (= (funcall folded) 1))
      ;; They stay open while you read another post.
      (kremvax-thread-previous-post)
      (kremvax-thread-next-post)
      (should (equal (kremvax-test--here) '("894d" "894d")))
      (should (= (funcall folded) 1)))
    ;; With nothing to open there.
    (kremvax-test--tree-line "fe93")
    (kremvax-thread-toggle)
    (should (equal (kremvax-test--messages (kremvax-thread-toggle))
                   '("This post is shown below")))
    (goto-char (point-max))
    (let ((err (should-error (kremvax-thread-toggle) :type 'user-error)))
      (should (equal (cadr err) "Nothing is folded here")))))

(ert-deftest kremvax-test-tree-click ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (let ((click (lambda (text)
                   (let ((position (save-excursion (goto-char (point-min))
                                                   (search-forward text)
                                                   (match-beginning 0))))
                     (should (eq (get-text-property position 'mouse-face) 'highlight))
                     (should (eq (key-binding [mouse-2] nil nil position)
                                 #'kremvax-thread-click))
                     (kremvax-thread-click
                      (list 'mouse-2 (list (get-buffer-window) position '(0 . 0) 0
                                           nil position)))))))
      (funcall click "Counterpoint")
      (should (equal (kremvax-test--here) '("f96c" "f96c")))
      (funcall click "2 posts")
      (should (string-search "RET hides them" (buffer-string)))
      (funcall click "Hal Abelson")
      (should (equal (kremvax-test--here) '("072a" "072a"))))))

(ert-deftest kremvax-test-tree-read-on ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-test--reply "threads" (kremvax-test--thread-list
                                    "comp.lang.lisp" '("next1" 2)))
    (let ((seen (list nil)) (scrolled nil))
      ;; Batch Emacs doesn't know what fits in a window.
      (cl-letf (((symbol-function 'window-end)
                 (lambda (&optional window _)
                   (should (eq (window-buffer window) (get-buffer "*kremvax post*")))
                   (with-current-buffer (window-buffer window)
                     (if (member kremvax--shown seen) (point-max) (point-min)))))
                ((symbol-function 'scroll-up-command)
                 (lambda (&optional _)
                   (should (eq (window-buffer) (get-buffer "*kremvax post*")))
                   (push kremvax--shown seen)
                   (setq scrolled (append scrolled (list (kremvax-test--short kremvax--shown)))))))
        ;; First through the post, then on to the next.
        (kremvax-thread-scroll)
        (should (equal scrolled '("9957")))
        (should (equal (kremvax-test--here) '("9957" "9957")))
        (kremvax-thread-scroll)
        (should (equal (kremvax-test--here) '("afe2" "afe2")))
        ;; On the line of another post, that one first.
        (kremvax-test--tree-line "f96c")
        (kremvax-thread-scroll)
        (should (equal (kremvax-test--here) '("f96c" "f96c")))
        ;; On a folded line, or a muted post, it goes on with the post below.
        (kremvax-test--find "2 posts")
        (kremvax-thread-scroll)
        (should (equal scrolled '("9957" "f96c")))
        (kremvax-test--tree-line "072a")
        (kremvax-thread-scroll)
        (should (equal (kremvax-test--here) '("74e0" "74e0")))
        (kremvax-test--in-post
          (kremvax-thread-scroll)
          (should (equal scrolled '("9957" "f96c" "74e0")))
          ;; After the last new post, the next thread.
          (kremvax-test--reply "show" (kremvax-test--json "show-new"))
          (kremvax-thread-scroll)
          (should (eq (window-buffer) (get-buffer "*kremvax post*"))))
        (should (member "--json show next1 --peek" (kremvax-test--calls)))
        (should (equal (cadr (kremvax-test--here))
                       (kremvax-test--short
                        (with-current-buffer "*kremvax thread*"
                          (alist-get 'id (seq-find (lambda (post) (alist-get 'unread post))
                                                   (alist-get 'posts kremvax--show)))))))
        (should (= 2 (length (window-list))))))))

(ert-deftest kremvax-test-tree-scroll-back ()
  (kremvax-test--with-stand-in
    (dolist (key '("DEL" "S-SPC"))
      (should (eq (keymap-lookup kremvax-thread-mode-map key) #'kremvax-thread-scroll-back)))
    (let ((where nil))
      (cl-letf (((symbol-function 'scroll-down-command)
                 (lambda (&optional arg) (push (list (buffer-name (window-buffer)) arg) where))))
        (kremvax-test--open-thread "show")
        (kremvax-thread-scroll-back 3)
        (kremvax-thread-toggle-tree)
        (kremvax-thread-scroll-back)
        (kremvax-test--in-post
          (kremvax-thread-scroll-back)))
      (should (equal where '(("*kremvax post*" nil) ("*kremvax post*" nil)
                             ("*kremvax thread*" 3)))))))

(ert-deftest kremvax-test-tree-switch ()
  (kremvax-test--with-stand-in
    (should (eq (keymap-lookup kremvax-thread-mode-map "T") #'kremvax-thread-toggle-tree))
    (kremvax-test--reply "mark-read" (kremvax-test--json "mark-read"))
    (kremvax-test--open-thread "show-tree")
    (should (equal (cadr (kremvax-test--calls)) "--json show fcf5629e"))
    (kremvax-test--find "Counterpoint")
    (forward-line -1)
    (set-window-point nil (point))
    (kremvax-thread-toggle-tree)
    ;; On the same post, with the posts that were new still marked.
    (should (eq kremvax-thread-view 'tree))
    (should (equal (kremvax-test--here) '("f96c" "f96c")))
    (should (equal (kremvax-test--tree-dots) '("9957" "afe2" "f7ea" "cf42" "956e" "74e0")))
    (should (= 1 (seq-count (lambda (call) (string-prefix-p "--json show" call))
                            (kremvax-test--calls))))
    ;; Back, from the window of the post.
    (kremvax-thread-next-new)
    (kremvax-test--in-post
      (kremvax-thread-toggle-tree))
    (should (eq kremvax-thread-view 'posts))
    (should (equal (car (last (kremvax-test--calls)))
                   "--json show 9957580ae43399c35a2ed5edc409c3428b105d35a15718c3cd8c8ad48b58148e"))
    (should (= 1 (length (window-list))))
    (should-not (get-buffer "*kremvax post*"))
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (with-current-buffer "*kremvax thread*"
      (should (string-prefix-p "956e" (kremvax-test--post-id)))
      (should (= (point) (window-point)))
      (should (looking-at-p "Guy Steele ✓"))
      (should-not truncate-lines)
      (should visual-line-mode)
      (should (string-prefix-p " comp.lang.lisp · " (kremvax--thread-header)))
      ;; From a folded line, the post above it.
      (kremvax-test--find "(2 posts")
      (set-window-point nil (point))
      (kremvax-thread-toggle-tree)
      (should (equal (kremvax-test--here) '("74e0" "74e0")))
      (kremvax-thread-toggle-tree)
      ;; From the subject, the first new post.
      (goto-char (point-min))
      (set-window-point nil (point))
      (kremvax-thread-toggle-tree)
      (should (equal (cadr (kremvax-test--here)) "9957")))))

(ert-deftest kremvax-test-tree-switch-stays ()
  ;; The next thread opens in the view you used last.
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-thread-toggle-tree)
    (kremvax-test--reply "show" (kremvax-test--json "show-new"))
    (kremvax-thread-show "d03c1b71")
    (should (member "--json show d03c1b71" (kremvax-test--calls)))
    (should (= 1 (length (window-list))))
    (set-buffer "*kremvax thread*")
    (kremvax-thread-toggle-tree)
    (kremvax-thread-show "fcf5629e")
    (should (member "--json show fcf5629e --peek" (kremvax-test--calls)))
    (should (= 2 (length (window-list))))
    ;; Set to all posts elsewhere, it closes the window below.
    (setq kremvax-thread-view 'posts)
    (kremvax-thread-show "fcf5629e")
    (should (= 1 (length (window-list))))
    (with-current-buffer "*kremvax thread*"
      (should-not kremvax--tree)
      (should-not truncate-lines))))

(ert-deftest kremvax-test-tree-switch-fails ()
  ;; If Kremvax can't show the thread, nothing changes.
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-test--reply "show" "" 1 "kremvax: no\n")
    (should-error (kremvax-thread-toggle-tree))
    (should (eq kremvax-thread-view 'tree))
    (should kremvax--tree)
    (should (equal (kremvax-test--here) '("9957" "9957")))))

(ert-deftest kremvax-test-tree-quit ()
  (kremvax-test--with-stand-in
    (let ((open (lambda ()
                  (with-current-buffer "*kremvax: comp.lang.lisp*"
                    (kremvax-threads-open))
                  (set-buffer "*kremvax thread*")))
          (lists (lambda ()
                   (seq-count (lambda (call) (string-prefix-p "--json threads" call))
                              (kremvax-test--calls))))
          (closed (lambda ()
                    (should-not (get-buffer "*kremvax thread*"))
                    (should-not (get-buffer "*kremvax post*"))
                    (should (= 1 (length (window-list))))
                    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*"))))))
      (kremvax-test--open-threads)
      (setq kremvax-thread-view 'tree)
      (kremvax-test--reply "mark-read" (kremvax-test--json "mark-read"))
      (kremvax-test--reply "show" (kremvax-test--json "show-tree"))
      (funcall open)
      (should (= 2 (funcall lists)))
      ;; The lists have counted all that was read.
      (kremvax-thread-quit)
      (funcall closed)
      (should (= 2 (funcall lists)))
      (funcall open)
      (kremvax-thread-next-new)
      (kremvax-test--in-post
        (kremvax-thread-quit))
      (funcall closed)
      ;; Now they count again.
      (should (= 4 (funcall lists)))
      ;; The post alone on the screen.
      (funcall open)
      (kremvax-test--in-post
        (delete-other-windows)
        (kremvax-thread-quit))
      (funcall closed)
      ;; Killed in another way.
      (funcall open)
      (kill-buffer "*kremvax thread*")
      (should-not (get-buffer "*kremvax post*"))
      (should (= 1 (length (window-list)))))))

(ert-deftest kremvax-test-tree-windows-closed ()
  ;; Whichever of the two is left, the keys bring back the other.
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-test--in-post
      (delete-other-windows)
      (kremvax-thread-next-new))
    (should (= 2 (length (window-list))))
    (should (eq (window-next-sibling (get-buffer-window "*kremvax thread*"))
                (get-buffer-window "*kremvax post*")))
    (should (equal (kremvax-test--here) '("afe2" "afe2")))
    (select-window (get-buffer-window "*kremvax thread*"))
    (set-buffer "*kremvax thread*")
    (delete-other-windows)
    (kremvax-thread-toggle)
    (should (= 2 (length (window-list))))
    (delete-other-windows)
    (kremvax-thread-scroll)
    (should (= 2 (length (window-list))))
    (should (equal (kremvax-test--here) '("afe2" "afe2")))
    ;; Killed, the post comes back too.
    (kill-buffer "*kremvax post*")
    (delete-other-windows)
    (kremvax-thread-next-new)
    (should (equal (kremvax-test--here) '("f7ea" "f7ea")))))

(ert-deftest kremvax-test-tree-height ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (let ((tree (get-buffer-window "*kremvax thread*"))
          (post (get-buffer-window "*kremvax post*")))
      ;; Eleven lines don't fit in a third.
      (should (<= (window-total-height tree)
                  (/ (+ (window-total-height tree) (window-total-height post)) 3)))
      (should (>= (window-total-height tree) 6))
      ;; Two do.
      (kremvax-test--reply "show" (kremvax-test--json "show-before"))
      (kremvax-thread-show "11b51b55")
      (should (= (window-body-height tree) 2))
      ;; Given another height, it keeps that.
      (adjust-window-trailing-edge tree 3)
      (kremvax-test--reply "show" (kremvax-test--json "show-tree"))
      (kremvax-thread-show "9957580a")
      (should (= (window-body-height tree) 5)))))

(ert-deftest kremvax-test-tree-no-room ()
  (kremvax-test--with-stand-in
    (split-window nil 3)
    (let ((err (should-error (kremvax-test--tree) :type 'user-error)))
      (should (equal (cadr err) "This window is too small for a tree and a post")))
    ;; Unseen, nothing was read.
    (should-not (kremvax-test--marked))))

(ert-deftest kremvax-test-tree-everything-folded ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree nil
                        (lambda ()
                          (let ((data (json-parse-string (kremvax-test--json "show-tree")
                                                         :object-type 'alist)))
                            (setf (alist-get 'lines data)
                                  [((hidden . [0 1 2]) (depth . 0))])
                            (seq-doseq (post (alist-get 'posts data))
                              (setf (alist-get 'unread post) :false))
                            (kremvax-test--reply "show" (json-serialize data)))))
    (should (= 1 (length (window-list))))
    (should (equal (kremvax-test--here) '(nil nil)))
    (should-not (kremvax-test--marked))
    (kremvax-thread-toggle)
    (kremvax-thread-next-post)
    (should (equal (kremvax-test--here) '("9957" "9957")))
    (should (= 2 (length (window-list))))))

(ert-deftest kremvax-test-tree-mark-read-fails ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-test--reply "mark-read" "" 1 "kremvax: disk full\n")
    (should-error (kremvax-thread-next-new))
    ;; You see it, but it stays new.
    (should (equal (kremvax-test--here) '("afe2" "afe2")))
    (should (member "afe2" (kremvax-test--tree-dots)))))

(ert-deftest kremvax-test-tree-other-keys ()
  ;; Trust, mutes and likes act on the post, from either window, and the
  ;; two are drawn again together.
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-thread-next-new)
    (kremvax-test--reply "like" (kremvax-test--json "like"))
    (setq kremvax-sync-after-post nil)
    (unwind-protect
        (kremvax-test--in-post
          (kremvax-like-post)
          (should (string-prefix-p "--json like afe2" (car (last (kremvax-test--calls)))))
          (should (string-search "♥ " (buffer-string)))
          (kremvax-test--reply "mute-author" (kremvax-test--json "mute-author"))
          (kremvax-test--reply "show" (string-replace
                                       "\"name\":\"Guy Steele\"" "\"name\":\"Guy L. Steele\""
                                       (kremvax-test--json "show-tree")))
          (kremvax-mute-author)
          (should (looking-at-p "Guy L\\. Steele")))
      (setq kremvax-sync-after-post t))
    (should (member "--json show 9957580ae43399c35a2ed5edc409c3428b105d35a15718c3cd8c8ad48b58148e --peek"
                    (kremvax-test--calls)))
    (should (equal (kremvax-test--here) '("afe2" "afe2")))
    (with-current-buffer "*kremvax thread*"
      (should (looking-at-p ".*Guy L\\. Steele"))
      ;; A folded post must be opened first.
      (kremvax-test--tree-line "072a")
      (let ((err (should-error (kremvax-like-post) :type 'user-error)))
        (should (equal (cadr err) "RET shows what is folded here first"))))))

(ert-deftest kremvax-test-tree-out-of-sight ()
  ;; It is drawn again, and marks nothing read.
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (switch-to-buffer (get-buffer-create "*scratch*"))
    (delete-other-windows)
    (kremvax-test--reply "show" (string-replace
                                 "\"name\":\"Alan Kay\"" "\"name\":\"Alan C. Kay\""
                                 (kremvax-test--json "show-tree")))
    (kremvax--refresh-all)
    (with-current-buffer "*kremvax thread*"
      (should (string-search "Alan C. Kay" (buffer-string))))
    (should (equal (kremvax-test--marked) '("9957")))
    (should (= 1 (length (window-list))))
    (should-not (member "--json show 9957580ae43399c35a2ed5edc409c3428b105d35a15718c3cd8c8ad48b58148e"
                        (kremvax-test--calls)))))

(ert-deftest kremvax-test-tree-timed-sync ()
  ;; New posts get a dot, and point and the post below stay.
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax-test--reply "sync" (kremvax-test--json "sync"))
    (kremvax)
    (kremvax-test--tree nil (lambda ()
                              (kremvax-test--reply
                               "show" (string-replace
                                       "\"unread\":true" "\"unread\":false"
                                       (kremvax-test--json "show-tree")))))
    (kremvax-test--tree-line "cf42")
    (kremvax-thread-toggle)
    (should-not (kremvax-test--tree-dots))
    (kremvax-test--reply "show" (kremvax-test--json "show-tree"))
    (let ((kremvax-sync-interval 5)
          (marked (kremvax-test--marked)))
      (kremvax-test--idle 5 (kremvax-test--timed-sync))
      (should (equal (kremvax-test--tree-dots)
                     '("9957" "afe2" "f7ea" "cf42" "f96c" "956e" "74e0")))
      (should (equal (kremvax-test--here) '("cf42" "cf42")))
      (should (equal (kremvax-test--marked) marked))
      (should-not (string-search "new post" (kremvax--thread-header))))))

(ert-deftest kremvax-test-tree-post-gone ()
  ;; You deleted your post, which nobody had answered.
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-test--tree-line "7918")
    (kremvax-thread-toggle)
    (let* ((data (kremvax-test--parse (kremvax-test--json "show-tree")))
           (posts (alist-get 'posts data)))
      (setf (alist-get 'posts data)
            (vconcat (seq-remove (lambda (post) (string-prefix-p "7918" (alist-get 'id post)))
                                 posts))
            (alist-get 'lines data)
            [((post . 0) (depth . 0)) ((post . 1) (depth . 1)) ((post . 2) (depth . 2))
             ((post . 5) (depth . 2)) ((post . 6) (depth . 3)) ((post . 7) (depth . 1))])
      (kremvax-test--tree-line "7918")
      (kremvax--thread-take data))
    (should (kremvax--post-by-id kremvax--shown))
    (should (equal (car (kremvax-test--here)) (cadr (kremvax-test--here))))))

(ert-deftest kremvax-test-tree-from-replies ()
  (kremvax-test--with-stand-in
    (setq kremvax-thread-view 'tree)
    (kremvax-test--start-replies)
    (kremvax-test--reply "mark-read" (kremvax-test--json "mark-read"))
    (kremvax-replies)
    (with-current-buffer "*kremvax replies*"
      (goto-char (kremvax--line-with 'kremvax-reply kremvax-test--nooga-reply))
      (set-window-point nil (point))
      (kremvax-replies-open))
    ;; Only the reply is read, not Mara's above it.
    (should (equal (kremvax-test--here) (make-list 2 (substring kremvax-test--nooga-reply 0 4))))
    (should (equal (kremvax-test--marked) (list (substring kremvax-test--nooga-reply 0 4))))
    (should (kremvax-test--tree-dots))
    (with-current-buffer "*kremvax thread*"
      (kremvax-thread-quit))
    (should (eq (window-buffer) (get-buffer "*kremvax replies*")))
    (should (= 1 (length (window-list))))))

(ert-deftest kremvax-test-tree-not-followed ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "groups" kremvax-test--no-groups)
    (kremvax-test--tree)
    (should (string-suffix-p
             "You don't follow comp.lang.lisp, so later posts may be missing: S looks for them\n"
             (buffer-string)))
    (goto-char (point-max))
    (should-error (kremvax-reply) :type 'user-error)))

(ert-deftest kremvax-test-tree-reply ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree)
    (kremvax-test--reply "reply" (kremvax-test--json "reply-draft"))
    (kremvax-test--tree-line "f96c")
    ;; Without a quote, the post stays above the draft.
    (kremvax-reply)
    (should (string-prefix-p "--json reply f96c"
                             (car (seq-filter (lambda (call) (string-search " --draft" call))
                                              (kremvax-test--calls)))))
    (kremvax-test--draft)
    (should (eq (window-buffer) (current-buffer)))
    (should (= 2 (length (window-list))))
    (let ((above (window-prev-sibling)))
      (should (eq (window-buffer above) (get-buffer "*kremvax post*")))
      (with-current-buffer "*kremvax post*"
        (should (looking-at-p "Alan Kay · "))))
    ;; A sync meanwhile leaves the windows alone.
    (kremvax--refresh-all)
    (should-not (get-buffer-window "*kremvax thread*"))
    (should (= 2 (length (window-list))))
    (kremvax-compose-kill)
    (should-not (kremvax-test--drafts))
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (should (= 2 (length (window-list))))
    (should (eq (window-next-sibling) (get-buffer-window "*kremvax post*")))
    (should (equal (kremvax-test--here) '("f96c" "f96c")))
    ;; With a quote, the draft has the place of both.
    (kremvax-test--in-post
      (kremvax-reply-with-quote))
    (kremvax-test--draft)
    (should (= 1 (length (window-list))))
    (should (eq (window-buffer) (current-buffer)))
    (kremvax-compose-kill)
    (should (equal (kremvax-test--here) '("f96c" "f96c")))
    (should (= 2 (length (window-list))))
    ;; So has a new thread.
    (kremvax-test--reply "post" (kremvax-test--json "post-draft"))
    (set-buffer "*kremvax thread*")
    (kremvax-post "comp.lang.lisp")
    (kremvax-test--draft)
    (should (= 1 (length (window-list))))
    (kremvax-compose-kill)
    (should (equal (kremvax-test--here) '("f96c" "f96c")))
    ;; However the windows were changed since, the tree comes back.
    (set-buffer "*kremvax thread*")
    (kremvax-reply)
    (kremvax-test--draft)
    (delete-other-windows)
    (kremvax-compose-kill)
    (should (equal (kremvax-test--here) '("f96c" "f96c")))
    (should (= 2 (length (window-list))))))

(ert-deftest kremvax-test-tree-reply-and-quit ()
  ;; After a draft, q still goes back to the list.
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (setq kremvax-thread-view 'tree)
    (kremvax-test--reply "mark-read" (kremvax-test--json "mark-read"))
    (kremvax-test--reply "show" (kremvax-test--json "show-tree"))
    (kremvax-test--reply "reply" (kremvax-test--json "reply-draft"))
    (dolist (command '(kremvax-reply kremvax-reply-with-quote))
      (set-buffer "*kremvax: comp.lang.lisp*")
      (kremvax-threads-open)
      (set-buffer "*kremvax thread*")
      (funcall command)
      (kremvax-test--draft)
      (kremvax-compose-kill)
      (set-buffer "*kremvax thread*")
      (kremvax-thread-quit)
      (should (= 1 (length (window-list))))
      (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*"))))))

(ert-deftest kremvax-test-tree-reply-send ()
  (kremvax-test--with-stand-in
    (kremvax-test--tree "show-before")
    (kremvax-test--tree-line (substring kremvax-test--kaz-reply 0 4))
    (kremvax-test--reply "reply.once" (kremvax-test--json "reply-draft"))
    (kremvax-test--reply "reply" (kremvax-test--json "reply"))
    (kremvax-test--reply "show" (kremvax-test--json "show-reply"))
    (kremvax-test--reply "sync" (kremvax-test--json "sync-sent"))
    (kremvax-reply)
    (kremvax-test--draft)
    (insert "And that is what makes restarts possible.\n")
    (kremvax-compose-send)
    ;; Your reply has a line in the tree, and shows below.
    (should (equal (kremvax-test--here) (make-list 2 (substring kremvax-test--my-reply 0 4))))
    (should (eq (window-buffer) (get-buffer "*kremvax thread*")))
    (with-current-buffer "*kremvax post*"
      (should (looking-at-p "alice · [-0-9: ]+ · not sent yet$")))
    (kremvax-test--reply "show" (kremvax-test--json "show-sent"))
    (kremvax-test--wait-for-sync)
    (with-current-buffer "*kremvax post*"
      (should (looking-at-p "alice · [-0-9: ]+$")))))

(provide 'kremvax-test)
;;; kremvax-test.el ends here
