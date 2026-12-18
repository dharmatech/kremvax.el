;;; kremvax-test.el --- Tests for kremvax.el  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Eduardo Cavazos

;; SPDX-License-Identifier: GPL-3.0-or-later

;;; Commentary:

;; Run with `make test'.  The tests run a stand-in for the `kremvax'
;; program, test/kremvax-stand-in, which prints JSON recorded from
;; Kremvax 0.1.0-alpha.8 (in test/json) or written in the test.  They
;; need neither Kremvax nor a relay.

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

(defun kremvax-test--calls ()
  "Return the arguments the stand-in got, as a string for each call."
  (let ((file (expand-file-name "calls" kremvax-test--dir)))
    (and (file-exists-p file)
         (with-temp-buffer
           (insert-file-contents file)
           (split-string (buffer-string) "\n" t)))))

(defmacro kremvax-test--with-stand-in (&rest body)
  "Run BODY with `kremvax-program' set to the stand-in."
  (declare (indent 0) (debug t))
  `(let* ((kremvax-test--dir (make-temp-file "kremvax-test" t))
          (kremvax-program (expand-file-name "kremvax-stand-in" kremvax-test--directory))
          (kremvax-home nil)
          (kremvax-sync-on-start nil)
          (kremvax--checked-program nil)
          (kremvax--profile nil)
          (kremvax--new-npub nil)
          (kremvax--sync-process nil)
          (kremvax--sync-again nil)
          (kremvax--sync-status nil)
          (text-quoting-style 'grave)
          (process-environment
           (append (list (concat "KREMVAX_STAND_IN=" kremvax-test--dir) "KREMVAX_HOME")
                   process-environment)))
     (make-directory (expand-file-name "replies" kremvax-test--dir))
     (unwind-protect
         (progn ,@body)
       (when (process-live-p kremvax--sync-process)
         (delete-process kremvax--sync-process))
       (dolist (name (cons "*kremvax sync*" (seq-filter (lambda (name) (string-prefix-p "*kremvax" name)) (mapcar #'buffer-name (buffer-list)))))
         (when (get-buffer name)
           (kill-buffer name)))
       (delete-directory kremvax-test--dir t))))

(defun kremvax-test--start ()
  "Have the stand-in answer the startup commands, with two groups."
  (kremvax-test--reply "version" (kremvax-test--json "version"))
  (kremvax-test--reply "profile" (kremvax-test--json "profile"))
  (kremvax-test--reply "groups" (kremvax-test--json "groups")))

(defun kremvax-test--wait-for-sync ()
  "Wait for the syncs running, and their sentinels, to end."
  (let ((deadline (+ (float-time) 10)))
    (while (and (or (kremvax--syncing-p)
                    (and kremvax--sync-process
                         (buffer-live-p (process-buffer kremvax--sync-process))))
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
      (should (string-match-p "Kremvax 0\\.1\\.0-alpha\\.8 or later is needed" (cadr err)))
      (should (string-match-p "unexpected argument '--json' found" (cadr err))))
    (should-not kremvax--checked-program)))

(ert-deftest kremvax-test-version-without-json ()
  (kremvax-test--with-stand-in
    (kremvax-test--reply "version" "{\"version\":\"0.1.0-alpha.9\",\"features\":[]}")
    (should-error (kremvax--check-version) :type 'user-error)))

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
  (kremvax-test--reply
   "init"
   "{\"pubkey\":\"0582e57a\",\"npub\":\"npub1qkpw273d92g0mkc0n6x3lg9wcy9mqjcszunj5akr5sw94l5kf58sggkev6\",\"relays\":[\"ws://127.0.0.1:7780\"]}")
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
                              (buffer-string))))))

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

;;;; Groups

(ert-deftest kremvax-test-groups ()
  (kremvax-test--with-stand-in
    (kremvax-test--start)
    (kremvax)
    (with-current-buffer "*kremvax*"
      (should (derived-mode-p 'kremvax-groups-mode))
      (should (equal (buffer-string)
                     (concat
                      "      2  comp.lang.lisp    4 threads  64 posts hidden\n"
                      "      6  test.kremvax      2 threads  859 posts hidden\n")))
      (should (equal (kremvax--groups-header)
                     " Kremvax · carol · People you don't know: collapsed"))
      (goto-char (point-min))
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
      (goto-char (point-min))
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
      (should (= (line-number-at-pos) 3)))))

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
                     "Synced: 5 new")))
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
      (goto-char (point-min))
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
                 "Synced: 5 new"))
  (should (equal (kremvax--sync-summary
                  (kremvax-test--parse
                   (concat "{\"sent\":[\"a\",\"b\"],\"unsent\":[{\"id\":\"c\",\"error\":\"no\"}],"
                           "\"relays\":[{\"url\":\"wss://one\",\"connected\":true,\"new\":3},"
                           "{\"url\":\"wss://two\",\"connected\":false,\"new\":0}]}")))
                 "Synced: 3 new, 2 sent, 1 not sent, 1 relay not reached (M-x kremvax-sync-details)")))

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
                   " comp.lang.lisp · People you don't know: shown · not subscribed: u subscribes"))
    (should (equal (buffer-string)
                   (concat "\nNo threads seen in comp.lang.lisp yet.  "
                           "u subscribes to it, and the sync fetches its posts.\n")))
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
      (goto-char (point-min))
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

(ert-deftest kremvax-test-thread-refresh ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-thread "show-new")
    (kremvax--refresh-all)
    (should (= (length (kremvax-test--calls)) 3))
    (set-window-buffer (selected-window) (get-buffer-create "*scratch*"))
    (kremvax--refresh-all)
    (should (= (length (kremvax-test--calls)) 3))))

(ert-deftest kremvax-test-thread-quit ()
  (kremvax-test--with-stand-in
    (kremvax-test--open-threads)
    (kremvax-test--reply "show" (kremvax-test--json "show-new"))
    (kremvax-threads-open)
    (with-current-buffer "*kremvax thread*"
      (kremvax-thread-quit))
    (should-not (get-buffer "*kremvax thread*"))
    (should (eq (window-buffer) (get-buffer "*kremvax: comp.lang.lisp*")))))

(provide 'kremvax-test)
;;; kremvax-test.el ends here
