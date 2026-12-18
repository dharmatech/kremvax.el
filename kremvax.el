;;; kremvax.el --- Usenet-style discussions on Nostr, with Kremvax  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Eduardo Cavazos

;; Author: Eduardo Cavazos
;; Version: 0.1.0-alpha1
;; Package-Requires: ((emacs "29.1"))
;; Keywords: comm, news
;; URL: https://github.com/dharmatech/kremvax.el
;; SPDX-License-Identifier: GPL-3.0-or-later

;; This file is not part of GNU Emacs.

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Kremvax is a Usenet-style discussion system on Nostr:
;; https://github.com/dharmatech/kremvax.
;;
;; This package is a front end for its command-line tool.  It runs
;; `kremvax --json' for each action and draws what it prints.  It has
;; no Nostr code of its own: trust, reading modes and what to hide are
;; all decided by `kremvax', and only drawn here.
;;
;; It needs Kremvax 0.1.0-alpha.8 or later.  Start with M-x kremvax.

;;; Code:

(require 'seq)
(require 'text-property-search)

;;;; Customization

(defgroup kremvax nil
  "Read and write Kremvax discussions."
  :group 'news
  :prefix "kremvax-"
  :link '(url-link :tag "Kremvax" "https://github.com/dharmatech/kremvax"))

(defcustom kremvax-program "kremvax"
  "The `kremvax' program: a file name, or a name to look for.
A name without a slash is looked for in the variable `exec-path'."
  :type 'string)

(defcustom kremvax-home nil
  "Kremvax's home directory, passed to `kremvax' as `--home'.
Nil uses the KREMVAX_HOME environment variable if Emacs has it, and
otherwise Kremvax's usual home."
  :type '(choice (const :tag "The usual home, or KREMVAX_HOME" nil)
                 (directory :tag "Directory")))

(defcustom kremvax-sync-on-start t
  "Whether \\[kremvax] starts a sync in the background when it starts."
  :type 'boolean)

(defface kremvax-unread '((t :inherit bold))
  "Face for groups with posts you haven't read.")

(defface kremvax-hidden '((t :inherit shadow))
  "Face for counts of the posts the reading mode hides.")

(defface kremvax-trusted '((t :inherit success))
  "Face for the mark of people you trust: ✓, or ✓ via someone.")

(defface kremvax-distrusted '((t :inherit error))
  "Face for the mark of people you don't trust: ✗.")

(defface kremvax-namesake '((t :inherit warning))
  "Face for the mark of someone with the name of a person you trust: !.")

(defconst kremvax-minimum-version "0.1.0-alpha.8"
  "The first Kremvax release this package works with.")

;;;; Text from other people

(defconst kremvax--unsafe-characters
  (rx (any (0 . 8) (11 . 31) (127 . 159)
           #x200e #x200f (#x202a . #x202e) (#x2066 . #x2069)))
  "Characters taken out of text from other people.
These are the control characters other than tab and newline, and the
bidirectional controls, as `kremvax' takes out of its own text output.")

(defun kremvax--clean (text)
  "TEXT without the characters in `kremvax--unsafe-characters'."
  (and text (replace-regexp-in-string kremvax--unsafe-characters "" text t t)))

(defun kremvax--clean-line (text)
  "TEXT cleaned and made one line, for names, groups and subjects."
  (and text (replace-regexp-in-string "[\t\n]+" " " (kremvax--clean text) t t)))

(defun kremvax--count (n word)
  "N and WORD, with an s on WORD unless N is 1."
  (format "%d %s%s" n word (if (= n 1) "" "s")))

;;;; Running kremvax

(define-error 'kremvax-error "Kremvax")

(defun kremvax--error-kind (err)
  "The kind of the `kremvax-error' ERR, such as \"not_found\"."
  (nth 2 err))

(defun kremvax--error-data (err)
  "The error object of the `kremvax-error' ERR, with its extra fields."
  (nth 3 err))

(defun kremvax--program ()
  "The file name of the `kremvax' program, or a `user-error' if none."
  (or (executable-find (if (string-search "/" kremvax-program)
                           (expand-file-name kremvax-program)
                         kremvax-program))
      (user-error "Can't find the `%s' program: install Kremvax %s or later, or set `kremvax-program'"
                  kremvax-program kremvax-minimum-version)))

(defun kremvax--arguments (args)
  "The arguments to give `kremvax' for ARGS: `--json', `--home', then ARGS."
  (append '("--json")
          (and kremvax-home (list "--home" (expand-file-name kremvax-home)))
          args))

(defun kremvax--first-line (&rest texts)
  "The first line of the first of TEXTS that isn't blank."
  (let ((text (seq-find (lambda (text)
                          (and text (string-match-p "[^ \t\n]" text)))
                        texts)))
    (if text
        (car (split-string (string-trim text) "\n"))
      "nothing")))

(defun kremvax--parse (args status output errors)
  "What `kremvax ARGS' printed, parsed.
STATUS is its exit status, OUTPUT what it printed on standard output,
and ERRORS what it printed on standard error.  Signal `kremvax-error'
when it printed an error, and `error' when it printed no JSON."
  (let* ((parsed (condition-case nil
                     (list (json-parse-string output
                                              :object-type 'alist
                                              :null-object nil
                                              :false-object nil))
                   (json-error nil)))
         (value (car parsed))
         (problem (and (consp value) (alist-get 'error value))))
    (cond
     (problem
      (signal 'kremvax-error
              (list (or (alist-get 'message problem) "unknown error")
                    (or (alist-get 'kind problem) "error")
                    problem)))
     ((and parsed (eql status 0)) value)
     (t (error "`kremvax %s' failed (%s): %s"
               (string-join args " ")
               (if (integerp status) (format "exit status %d" status) status)
               (kremvax--first-line errors output))))))

(defun kremvax--call (args)
  "Run `kremvax' with ARGS and wait for it.
Return its exit status, standard output and standard error, as a list."
  (let ((program (kremvax--program))
        (errors (make-temp-file "kremvax-errors"))
        (default-directory (expand-file-name "~/"))
        (coding-system-for-read 'utf-8-unix)
        (coding-system-for-write 'utf-8-unix))
    (unwind-protect
        (with-temp-buffer
          (let ((status (apply #'call-process program nil (list t errors) nil
                               (kremvax--arguments args))))
            (list status
                  (buffer-substring-no-properties (point-min) (point-max))
                  (with-temp-buffer
                    (insert-file-contents errors)
                    (buffer-string)))))
      (delete-file errors))))

(defun kremvax--run (&rest args)
  "Run `kremvax --json ARGS' and return what it printed, parsed.
Signal `kremvax-error' when it printed an error."
  (apply #'kremvax--parse args (kremvax--call args)))

(defun kremvax--run-async (args callback on-error)
  "Run `kremvax --json ARGS' in the background, and return its process.
When it ends, call CALLBACK with what it printed, parsed, or ON-ERROR
with the error if it failed."
  (let* ((program (kremvax--program))
         (default-directory (expand-file-name "~/"))
         (output (generate-new-buffer " *kremvax output*" t))
         (errors (generate-new-buffer " *kremvax errors*" t))
         (stderr (make-pipe-process :name "kremvax errors" :buffer errors
                                    :coding 'utf-8-unix :noquery t
                                    :sentinel #'ignore)))
    (make-process
     :name "kremvax"
     :buffer output
     :stderr stderr
     :command (cons program (kremvax--arguments args))
     :coding 'utf-8-unix
     :connection-type 'pipe
     :noquery t
     :sentinel
     (lambda (process _event)
       (unless (process-live-p process)
         (let ((status (process-exit-status process))
               (out (with-current-buffer output (buffer-string)))
               (err (with-current-buffer errors (buffer-string))))
           (delete-process stderr)
           (kill-buffer output)
           (kill-buffer errors)
           (let ((value (condition-case problem
                            (list (kremvax--parse args status out err))
                          (error (funcall on-error problem) nil))))
             (when value
               (funcall callback (car value))))))))))

;;;; Errors

(defun kremvax--relay-problems (relays)
  "The RELAYS that weren't reached, each with its problems, in one line."
  (mapconcat (lambda (relay)
               (let ((problems (alist-get 'problems relay)))
                 (concat (kremvax--clean-line (alist-get 'url relay))
                         (if (seq-empty-p problems)
                             ""
                           (format " (%s)" (mapconcat #'kremvax--clean-line
                                                      problems "; "))))))
             (seq-remove (lambda (relay) (alist-get 'connected relay)) relays)
             ", "))

(defun kremvax--describe-error (err)
  "A sentence for people about the error ERR."
  (if (not (eq (car err) 'kremvax-error))
      (error-message-string err)
    (let ((message (kremvax--clean-line (cadr err)))
          (data (kremvax--error-data err)))
      (pcase (kremvax--error-kind err)
        ("usage"
         (concat "kremvax.el ran `kremvax' wrongly, which is a bug in "
                 "kremvax.el; please report it: " message))
        ("not_initialized"
         "Kremvax has no identity here yet: M-x kremvax offers to make one")
        ("no_relays"
         "You have no relays: add one with `kremvax relay add URL' in a terminal")
        ("unreached"
         (concat "No relay could be reached: "
                 (kremvax--relay-problems (alist-get 'relays data))))
        (_ (concat "kremvax: " message))))))

(defmacro kremvax--with-errors (&rest body)
  "Run BODY, and show a `kremvax-error' it signals as a `user-error'."
  (declare (indent 0) (debug t))
  `(condition-case err
       (progn ,@body)
     (kremvax-error (user-error "%s" (kremvax--describe-error err)))))

;;;; Starting

(defvar kremvax--checked-program nil
  "The `kremvax' program that passed the version check.")

(defvar kremvax--profile nil
  "Your profile, as `kremvax profile' printed it when Kremvax started.")

(defvar kremvax--new-npub nil
  "The npub of the identity \\[kremvax] just made, if it made one.")

(defun kremvax--check-version ()
  "Make sure `kremvax-program' is a Kremvax that has `--json'."
  (let ((program (kremvax--program)))
    (unless (equal program kremvax--checked-program)
      (pcase-let* ((`(,status ,output ,errors) (kremvax--call '("version")))
                   (version (ignore-errors
                              (kremvax--parse '("version") status output errors))))
        (unless (and (consp version)
                     (seq-contains-p (alist-get 'features version) "json"))
          (user-error "Kremvax %s or later is needed, and `%s --json version' printed: %s"
                      kremvax-minimum-version program
                      (kremvax--clean-line (kremvax--first-line errors output))))
        (setq kremvax--checked-program program)))))

(defun kremvax--home-name ()
  "Return the name of the home for Kremvax to use, or nil for the usual one."
  (let ((home (or kremvax-home (getenv "KREMVAX_HOME"))))
    (and home (not (string-empty-p home))
         (abbreviate-file-name (expand-file-name home)))))

(defun kremvax--read-profile ()
  "Your profile, after offering to make an identity if there is none."
  (condition-case err
      (kremvax--run "profile")
    (kremvax-error
     (unless (equal (kremvax--error-kind err) "not_initialized")
       (signal (car err) (cdr err)))
     (kremvax--offer-identity)
     (kremvax--run "profile"))))

(defun kremvax--offer-identity ()
  "Offer to make an identity, since there is none."
  (let ((home (kremvax--home-name)))
    (pcase (car (read-multiple-choice
                 (if home
                     (format "Kremvax has no identity in %s yet" home)
                   "Kremvax has no identity yet")
                 '((?n "new" "Make a new identity")
                   (?k "key I have" "Use a key from another Nostr client")
                   (?q "quit" "Not now"))))
      (?n (kremvax--make-identity))
      (?k (user-error "To use a key you already have, run `kremvax%s init --import' in a terminal, then M-x kremvax again"
                      (if home
                          (concat " --home " (shell-quote-argument (expand-file-name home)))
                        "")))
      (_ (user-error "No identity yet")))))

(defun kremvax--make-identity ()
  "Make a new identity, asking for your name and your relays."
  (let* ((name (string-trim (read-string "Your name, as others will see it: ")))
         (relay (pcase (car (read-multiple-choice
                             "Relays: the public ones, where anyone can read what you post, or another"
                             '((?p "public" "nos.lol and relay.primal.net: anyone can read what you post there")
                               (?o "other" "A relay you name, such as ws://127.0.0.1:7777"))))
                  (?o (let ((url (string-trim (read-string "Relay (such as ws://127.0.0.1:7777): "))))
                        (if (string-empty-p url) (user-error "No relay given") url)))))
         (identity (apply #'kremvax--run "init" (and relay (list "--relay" relay)))))
    (unless (string-empty-p name)
      (kremvax--run "profile" "set" "--name" name))
    (setq kremvax--new-npub (alist-get 'npub identity))
    (message "Made your identity: %s" kremvax--new-npub)))

(defun kremvax--short-npub (npub)
  "Return NPUB shortened, the way Kremvax names people with no name."
  (if (> (length npub) 18)
      (concat (substring npub 0 11) "…" (substring npub -4))
    npub))

(defun kremvax--profile-name ()
  "Your name, or your short npub if you have none."
  (or (kremvax--clean-line (alist-get 'name kremvax--profile))
      (let ((npub (alist-get 'npub kremvax--profile)))
        (and npub (kremvax--short-npub npub)))))

;;;; Syncing

(defvar kremvax--sync-process nil
  "The `kremvax sync' running in the background, if any.")

(defvar kremvax--sync-again nil
  "Whether to sync again when the running sync ends.")

(defvar kremvax--sync-status nil
  "How the last sync of this session went, for header lines.")

(defvar-local kremvax--refresh nil
  "The function that redraws this Kremvax buffer from the local store.")

(defun kremvax--syncing-p ()
  "Whether a sync is running."
  (process-live-p kremvax--sync-process))

(defun kremvax--mode-line ()
  "Return the text for the mode line of a Kremvax buffer, after its mode."
  (if (kremvax--syncing-p) "[sync]" ""))

(defun kremvax-sync (&optional note)
  "Send what you wrote and fetch new posts, in the background.
The Kremvax buffers redraw when it ends.  NOTE, from a program, is
said in place of \"Syncing...\"."
  (interactive)
  (kremvax--check-version)
  (if (kremvax--syncing-p)
      (if (not note)
          (message "Kremvax is already syncing")
        (setq kremvax--sync-again t)
        (message "%s; that starts when the sync running now ends" note))
    (setq kremvax--sync-process
          (kremvax--run-async '("sync") #'kremvax--sync-done #'kremvax--sync-failed))
    (force-mode-line-update t)
    (message "%s" (or note "Syncing..."))))

(defun kremvax--sync-summary (report)
  "One line about the sync REPORT, for the echo area."
  (let* ((relays (alist-get 'relays report))
         (new (seq-reduce (lambda (sum relay) (+ sum (or (alist-get 'new relay) 0)))
                          relays 0))
         (sent (length (alist-get 'sent report)))
         (unsent (length (alist-get 'unsent report)))
         (unreached (seq-count (lambda (relay) (not (alist-get 'connected relay)))
                               relays)))
    (concat (format "Synced: %d new" new)
            (if (> sent 0) (format ", %d sent" sent) "")
            (if (> unsent 0) (format ", %d not sent" unsent) "")
            (if (> unreached 0)
                (format ", %s not reached" (kremvax--count unreached "relay"))
              "")
            (if (> (+ unsent unreached) 0) " (M-x kremvax-sync-details)" ""))))

(defun kremvax--write-sync-details (relays unsent)
  "Write what each of RELAYS did, and the UNSENT items, to *kremvax sync*."
  (with-current-buffer (get-buffer-create "*kremvax sync*")
    (unless (derived-mode-p 'special-mode)
      (special-mode))
    (let ((inhibit-read-only t))
      (erase-buffer)
      (insert (format-time-string "Sync of %Y-%m-%d %H:%M:%S\n\n"))
      (seq-doseq (relay relays)
        (insert (kremvax--clean-line (alist-get 'url relay)) ": "
                (if (alist-get 'connected relay)
                    (format "%d new, %d already here"
                            (or (alist-get 'new relay) 0)
                            (or (alist-get 'duplicates relay) 0))
                  "not reached")
                "\n")
        (seq-doseq (problem (alist-get 'problems relay))
          (insert "  " (kremvax--clean-line problem) "\n"))
        (when (alist-get 'capped relay)
          (insert "  stopped at its limit; older posts were left out\n"))
        (let ((invalid (or (alist-get 'invalid relay) 0)))
          (when (> invalid 0)
            (insert (format "  dropped %s (bad signature, future date, or not what was asked for)\n"
                            (kremvax--count invalid "event"))))))
      (unless (seq-empty-p unsent)
        (insert "\nNot sent yet; tried again at the next sync:\n")
        (seq-doseq (item unsent)
          (insert "  " (substring (alist-get 'id item) 0 8) ": "
                  (kremvax--clean-line (alist-get 'error item)) "\n")))
      (set-buffer-modified-p nil)
      (goto-char (point-min)))))

(defun kremvax--sync-ended ()
  "Update the mode lines, and sync again if asked to meanwhile."
  (force-mode-line-update t)
  (when kremvax--sync-again
    (setq kremvax--sync-again nil)
    (kremvax-sync)))

(defun kremvax--sync-done (report)
  "Tell what happened in the sync REPORT, and redraw the Kremvax buffers."
  (setq kremvax--sync-status (format-time-string "synced %H:%M"))
  (kremvax--write-sync-details (alist-get 'relays report) (alist-get 'unsent report))
  (kremvax--refresh-all)
  (message "%s" (kremvax--sync-summary report))
  (kremvax--sync-ended))

(defun kremvax--sync-failed (err)
  "Show the error ERR that ended a sync."
  (setq kremvax--sync-status (format-time-string "sync failed %H:%M"))
  (when (equal (kremvax--error-kind err) "unreached")
    (kremvax--write-sync-details (alist-get 'relays (kremvax--error-data err)) nil))
  (message "Sync failed: %s" (kremvax--describe-error err))
  (kremvax--sync-ended))

(defun kremvax-sync-details ()
  "Show what the last sync did: each relay, and anything not sent."
  (interactive)
  (let ((buffer (get-buffer "*kremvax sync*")))
    (if buffer
        (display-buffer buffer)
      (message "No sync has ended yet in this session"))))

;;;; Redrawing

(defun kremvax--refresh-all ()
  "Redraw every Kremvax buffer from the local store."
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (when kremvax--refresh
        (condition-case err
            (funcall kremvax--refresh)
          (error (message "%s" (kremvax--describe-error err))))))))

(defun kremvax--place-at (property position)
  "Where POSITION is: the value of PROPERTY on its line, and the line number."
  (save-excursion
    (goto-char position)
    (cons (get-text-property (line-beginning-position) property)
          (line-number-at-pos))))

(defun kremvax--find-place (property place)
  "The position of PLACE, from `kremvax--place-at' with PROPERTY.
That is the line whose PROPERTY has the same value, or else the line
with the same number."
  (save-excursion
    (goto-char (point-min))
    (let ((match (and (car place)
                      (text-property-search-forward property (car place) t))))
      (if match
          (prop-match-beginning match)
        (forward-line (1- (cdr place)))
        (when (and (eobp) (not (bobp)))
          (forward-line -1))
        (point)))))

(defun kremvax--redraw (property insert)
  "Erase this buffer and call INSERT to fill it again, keeping the place.
Point, in the buffer and in each window showing it, goes back to the
line whose PROPERTY has the value it had, or else to the same line."
  (let* ((windows (get-buffer-window-list nil nil t))
         (places (mapcar (lambda (position) (kremvax--place-at property position))
                         (cons (point) (mapcar #'window-point windows))))
         (inhibit-read-only t))
    (erase-buffer)
    (funcall insert)
    (set-buffer-modified-p nil)
    (goto-char (kremvax--find-place property (car places)))
    (seq-mapn (lambda (window place)
                (set-window-point window (kremvax--find-place property place)))
              windows (cdr places))))

(defun kremvax--next-line-where (property direction)
  "Go DIRECTION lines at a time to the next line where PROPERTY is set.
A number counts as set when it is above 0.  DIRECTION is 1 or -1.
Return nil, and stay, if there is none."
  (let ((found (save-excursion
                 (catch 'found
                   (while (zerop (forward-line direction))
                     (let ((value (get-text-property (point) property)))
                       (when (if (numberp value) (> value 0) value)
                         (throw 'found (point)))))))))
    (when found
      (goto-char found))))

;;;; Groups

(defvar-local kremvax--groups nil
  "What `kremvax groups' printed, for this buffer.")

(defvar-local kremvax--buffer-home nil
  "The home this groups buffer was drawn from, as `kremvax--home-name' says.")

(defvar-keymap kremvax-groups-mode-map
  :doc "Keys in the Kremvax groups buffer."
  "RET" #'kremvax-groups-open
  "SPC" #'kremvax-groups-open
  "n" #'kremvax-groups-next-unread
  "p" #'kremvax-groups-previous-unread
  "u" #'kremvax-unsubscribe
  "U" #'kremvax-subscribe
  "j" #'kremvax-threads
  "/" #'kremvax-reading-mode
  "g" #'kremvax-sync)

(define-derived-mode kremvax-groups-mode special-mode "Kremvax"
  "Major mode for Kremvax's groups buffer, the groups you follow.
Each line is a group, with the number of posts you haven't read.

\\{kremvax-groups-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--groups-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--groups-draw)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--groups-header)))
  (setq truncate-lines t))

(defun kremvax--mode-words (mode)
  "What the reading MODE does to people you don't know, in words."
  (pcase mode
    ("everyone" "shown")
    ("collapse" "collapsed")
    ("trusted" "left out")
    (_ (kremvax--clean-line mode))))

(defun kremvax--groups-header ()
  "The header line of the groups buffer."
  (let ((mode (alist-get 'mode kremvax--groups))
        (home kremvax--buffer-home))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list "Kremvax"
                          (kremvax--profile-name)
                          (and mode (concat "People you don't know: "
                                            (kremvax--mode-words mode)))
                          (if (kremvax--syncing-p) "syncing..." kremvax--sync-status)
                          (and home (concat "home " home))))
              " · ")))))

(defun kremvax--group-line (group width)
  "The line for GROUP in the groups buffer, with its name padded to WIDTH."
  (let* ((name (alist-get 'group group))
         (unread (or (alist-get 'unread group) 0))
         (threads (or (alist-get 'threads group) 0))
         (hidden (or (alist-get 'hidden_posts group) 0)))
    (propertize
     (concat (format "%7s  " (if (> unread 0) unread ""))
             (propertize (truncate-string-to-width (kremvax--clean-line name)
                                                   width nil ?\s)
                         'face (and (> unread 0) 'kremvax-unread))
             (format "  %11s" (kremvax--count threads "thread"))
             (if (> hidden 0)
                 (propertize (format "  %s hidden" (kremvax--count hidden "post"))
                             'face 'kremvax-hidden)
               "")
             "\n")
     'kremvax-group name
     'kremvax-unread-count unread)))

(defun kremvax--groups-draw ()
  "Redraw the groups buffer from the local store."
  (let* ((data (kremvax--run "groups"))
         (groups (alist-get 'groups data))
         (width (seq-reduce (lambda (width group)
                              (max width (string-width (kremvax--clean-line
                                                        (alist-get 'group group)))))
                            groups 14)))
    (setq kremvax--groups data)
    (setq kremvax--buffer-home (kremvax--home-name))
    (kremvax--redraw
     'kremvax-group
     (lambda ()
       (if (seq-empty-p groups)
           (insert (substitute-command-keys
                    "\nYou follow no groups yet.  \\<kremvax-groups-mode-map>\\[kremvax-subscribe] subscribes to one, such as nostr.apps.kremvax.\n"))
         (seq-doseq (group groups)
           (insert (kremvax--group-line group width))))))))

;;;###autoload
(defun kremvax ()
  "Read Kremvax discussions, starting from the groups you follow.
The first time, check that `kremvax-program' is recent enough, offer
to make an identity if there is none, and start a sync."
  (interactive)
  (kremvax--with-errors
    (kremvax--check-version)
    (setq kremvax--new-npub nil)
    (setq kremvax--profile (kremvax--read-profile))
    (let* ((home (kremvax--home-name))
           (old (get-buffer "*kremvax*"))
           (starting (or (not old)
                         (not (equal home (buffer-local-value 'kremvax--buffer-home old)))))
           (buffer (get-buffer-create "*kremvax*")))
      (with-current-buffer buffer
        (unless (derived-mode-p 'kremvax-groups-mode)
          (kremvax-groups-mode))
        (kremvax--groups-draw))
      (pop-to-buffer-same-window buffer)
      (when (and starting kremvax-sync-on-start)
        (kremvax-sync (and kremvax--new-npub
                           (format "Made your identity, %s; syncing"
                                   kremvax--new-npub)))))))

(defun kremvax--group-at-point ()
  "The name of the group on this line, or nil."
  (get-text-property (line-beginning-position) 'kremvax-group))

(defun kremvax-groups-next-unread ()
  "Go to the next group with posts you haven't read."
  (interactive nil kremvax-groups-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count 1)
    (message "No more groups with unread posts")))

(defun kremvax-groups-previous-unread ()
  "Go to the previous group with posts you haven't read."
  (interactive nil kremvax-groups-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count -1)
    (message "No earlier groups with unread posts")))

(defun kremvax--node-groups (nodes)
  "The names of the groups in NODES from `kremvax browse', and under them."
  (seq-mapcat (lambda (node)
                (append (and (alist-get 'own node) (list (alist-get 'group node)))
                        (kremvax--node-groups (alist-get 'children node))))
              nodes))

(defun kremvax--seen-groups (&optional all)
  "The groups seen so far that you don't follow, from `kremvax browse'.
With ALL, the groups you follow too."
  (let ((browse (kremvax--run "browse")))
    (seq-filter (lambda (name)
                  (and (equal name (kremvax--clean-line name))
                       (or all
                           (not (seq-contains-p (alist-get 'subscribed browse) name)))))
                (kremvax--node-groups (vconcat (alist-get 'groups browse)
                                               (alist-get 'other_clients browse))))))

(defun kremvax--read-group (prompt &optional all)
  "Read a group's name with PROMPT, completing from the groups seen.
The groups you follow are left out of the completions, unless ALL."
  (let ((name (string-trim (completing-read prompt (kremvax--with-errors
                                                     (kremvax--seen-groups all))))))
    (when (string-empty-p name)
      (user-error "No group given"))
    name))

(defun kremvax-subscribe (group)
  "Subscribe to GROUP, then sync to fetch its posts.
Interactively, read its name, completing from the groups seen so far."
  (interactive (list (kremvax--read-group "Subscribe to group: ")))
  (kremvax--with-errors
    (let ((result (kremvax--run "subscribe" group)))
      (if (not (alist-get 'changed result))
          (message "You already follow %s" group)
        (kremvax--refresh-all)
        (kremvax-sync (format "Subscribed to %s; syncing to fetch its posts" group))))))

(defun kremvax-unsubscribe (group)
  "Unsubscribe from GROUP, the group on this line, after asking."
  (interactive (list (or (kremvax--group-at-point)
                         (user-error "No group on this line")))
               kremvax-groups-mode)
  (let ((name (kremvax--clean-line group)))
    (when (y-or-n-p (format "Unsubscribe from %s? " name))
      (kremvax--with-errors
        (kremvax--run "unsubscribe" group)
        (kremvax--refresh-all)
        (message "Unsubscribed from %s" name)))))

;;;; People

(defun kremvax--person-name (person)
  "The name of PERSON, an object from `kremvax --json', cleaned."
  (or (kremvax--clean-line (alist-get 'name person))
      (kremvax--short-npub (or (alist-get 'npub person) ""))))

(defun kremvax--person-marks (person)
  "Return the trust mark of PERSON, as in the `kremvax' text output.
The marks are ✓ for someone you trust, ✓ via bob for someone you trust
through bob, ✗ for someone you don't trust, and ! for someone with the
name of a person you trust but another key.  Each mark has a tooltip."
  (let ((name (kremvax--person-name person))
        (via (alist-get 'via person)))
    (string-join
     (delq nil
           (list
            (cond
             ((alist-get 'distrusted person)
              (propertize "✗" 'face 'kremvax-distrusted
                          'help-echo "You don't trust them: nobody's vouch counts for them"))
             ((not (seq-empty-p via))
              (propertize (concat "✓ via " (kremvax--person-name (elt via (1- (length via)))))
                          'face 'kremvax-trusted
                          'help-echo (concat "Trusted through others: you → "
                                             (mapconcat #'kremvax--person-name via " → ")
                                             " → " name)))
             ((alist-get 'trusted person)
              (propertize "✓" 'face 'kremvax-trusted 'help-echo "You trust them")))
            (and (alist-get 'shares_trusted_name person)
                 (propertize "!" 'face 'kremvax-namesake
                             'help-echo (concat "Not the " name
                                                " you trust: the same name, another key")))))
     " ")))

(defun kremvax--person-cell (person width)
  "Return PERSON's name and trust mark, cut or padded to WIDTH columns.
The name is cut first, so that the marks stay."
  (let* ((marks (kremvax--person-marks person))
         (room (if (string-empty-p marks) width (- width 1 (string-width marks))))
         (name (truncate-string-to-width (kremvax--person-name person)
                                         (max 6 room) nil nil "…")))
    (truncate-string-to-width (if (string-empty-p marks) name (concat name " " marks))
                              width nil ?\s "…")))

(defun kremvax--age (time &optional now)
  "How long before NOW, or now, TIME was, shortly: 5m, 3h, 2d or a date.
TIME and NOW are in Unix seconds."
  (let ((seconds (- (or now (float-time)) time)))
    (cond ((< seconds 60) "now")
          ((< seconds 3600) (format "%dm" (floor seconds 60)))
          ((< seconds 86400) (format "%dh" (floor seconds 3600)))
          ((< seconds (* 7 86400)) (format "%dd" (floor seconds 86400)))
          ((< seconds (* 300 86400)) (format-time-string "%b %e" time))
          (t (format-time-string "%Y-%m-%d" time)))))

;;;; Reading mode

(defun kremvax--read-reading-mode ()
  "Read a reading mode, saying which one is set now."
  (let ((now (kremvax--with-errors (alist-get 'mode (kremvax--run "reading-mode")))))
    (cadr (read-multiple-choice
           (format "People you don't know (now %s)" (kremvax--mode-words now))
           '((?e "everyone" "Show everyone's posts")
             (?c "collapse" "Fold each run of posts by people you don't know into one line")
             (?t "trusted" "Show only the people you trust, and the people they reply to"))))))

(defun kremvax-reading-mode (mode)
  "Set the reading MODE, which decides what you see of people you don't know.
MODE is \"everyone\", \"collapse\" or \"trusted\".  Every Kremvax buffer
redraws in the new mode."
  (interactive (list (kremvax--read-reading-mode)))
  (kremvax--with-errors
    (let* ((result (kremvax--run "reading-mode" mode))
           (words (kremvax--mode-words (alist-get 'mode result))))
      (kremvax--refresh-all)
      (if (alist-get 'changed result)
          (message "People you don't know: %s" words)
        (message "People you don't know were already %s" words)))))

;;;; Threads

(defconst kremvax--subject-width 40
  "The width of the subject column in thread lists.")

(defconst kremvax--author-width 34
  "The width of the author column in thread lists.")

(defvar-local kremvax--group nil
  "The group this thread list shows.")

(defvar-local kremvax--threads nil
  "What `kremvax threads' printed, for this thread list.")

(defvar-local kremvax--unfolded nil
  "The folded parts of this thread list that are open.
They are `strangers', the threads started by people you don't know,
and `muted', the threads you muted.")

(defvar-keymap kremvax-threads-mode-map
  :doc "Keys in a Kremvax thread list."
  "RET" #'kremvax-threads-open
  "SPC" #'kremvax-threads-open
  "n" #'kremvax-threads-next-unread
  "p" #'kremvax-threads-previous-unread
  "N" #'kremvax-threads-next
  "P" #'kremvax-threads-previous
  "u" #'kremvax-threads-toggle-subscription
  "/" #'kremvax-reading-mode
  "g" #'kremvax-sync
  "q" #'kremvax-threads-quit)

(define-derived-mode kremvax-threads-mode special-mode "Kremvax Threads"
  "Major mode for a Kremvax thread list, the threads in one group.
Each line is a thread: its subject, the person who started it with
their trust marks, its replies, and how long ago its last post was.
A dot marks threads with posts you haven't read.  Threads started by
people you don't know, and threads you muted, are folded at the end.

\\{kremvax-threads-mode-map}"
  :interactive nil
  (setq-local kremvax--refresh #'kremvax--threads-draw)
  (setq-local revert-buffer-function (lambda (&rest _) (kremvax--threads-draw)))
  (setq-local mode-line-process '(:eval (kremvax--mode-line)))
  (setq-local header-line-format '(:eval (kremvax--threads-header)))
  (setq truncate-lines t))

(defun kremvax--threads-header ()
  "The header line of a thread list."
  (let ((mode (alist-get 'mode kremvax--threads)))
    (string-replace
     "%" "%%"
     (concat " "
             (string-join
              (delq nil
                    (list (kremvax--clean-line kremvax--group)
                          (and mode (concat "People you don't know: "
                                            (kremvax--mode-words mode)))
                          (if (alist-get 'subscribed kremvax--threads)
                              "subscribed"
                            (substitute-command-keys
                             "not subscribed: \\<kremvax-threads-mode-map>\\[kremvax-threads-toggle-subscription] subscribes"))
                          (if (kremvax--syncing-p) "syncing..." kremvax--sync-status)))
              " · ")))))

(defun kremvax--thread-line (thread now)
  "The line for THREAD in a thread list, with ages counted back from NOW."
  (let ((unread (or (alist-get 'unread thread) 0))
        (hidden (or (alist-get 'hidden_replies thread) 0))
        (muted (or (alist-get 'muted_replies thread) 0)))
    (propertize
     (concat " "
             (if (> unread 0)
                 (propertize "●" 'face 'kremvax-unread
                             'help-echo (format "%d unread" unread))
               " ")
             " "
             (propertize (truncate-string-to-width
                          (or (kremvax--clean-line (alist-get 'subject thread)) "")
                          kremvax--subject-width nil ?\s "…")
                         'face (and (> unread 0) 'kremvax-unread))
             "  "
             (kremvax--person-cell (alist-get 'author thread) kremvax--author-width)
             (format "  %7d  %-6s" (or (alist-get 'replies thread) 0)
                     (kremvax--age (alist-get 'last_post_at thread) now))
             (propertize
              (concat (if (> hidden 0) (format "  +%d hidden" hidden) "")
                      (if (> muted 0) (format "  +%d muted" muted) "")
                      (pcase (alist-get 'muted thread)
                        ("thread" "  (you muted this thread)")
                        ("author" "  (you muted its author)")
                        (_ "")))
              'face 'kremvax-hidden)
             "\n")
     'kremvax-thread (alist-get 'id thread)
     'kremvax-unread-count unread)))

(defun kremvax--insert-fold (fold threads what now)
  "Insert the folded part FOLD of a thread list, holding THREADS.
WHAT says what they are, with %s for how many threads.  NOW is for
their ages."
  (when threads
    (let ((open (memq fold kremvax--unfolded)))
      (insert (propertize
               (concat " ── "
                       (format what (kremvax--count (length threads) "thread"))
                       ": RET"
                       (if open " hides " " shows ")
                       (if (cdr threads) "them" "it")
                       "\n")
               'face 'kremvax-hidden
               'kremvax-fold fold))
      (when open
        (dolist (thread threads)
          (insert (kremvax--thread-line thread now)))))))

(defun kremvax--threads-render ()
  "Draw this thread list again from what `kremvax threads' printed."
  (let* ((threads (append (alist-get 'threads kremvax--threads) nil))
         (muted (seq-filter (lambda (thread) (alist-get 'muted thread)) threads))
         (strangers (seq-filter (lambda (thread)
                                  (and (alist-get 'hidden thread)
                                       (not (alist-get 'muted thread))))
                                threads))
         (shown (seq-remove (lambda (thread)
                              (or (alist-get 'hidden thread) (alist-get 'muted thread)))
                            threads))
         (name (kremvax--clean-line kremvax--group))
         (now (float-time)))
    (kremvax--redraw
     'kremvax-thread
     (lambda ()
       (cond
        (threads
         (insert (propertize
                  (concat "   "
                          (truncate-string-to-width "Subject" kremvax--subject-width nil ?\s)
                          "  "
                          (truncate-string-to-width "Started by" kremvax--author-width nil ?\s)
                          "  Replies  Last\n")
                  'face 'kremvax-hidden))
         (dolist (thread shown)
           (insert (kremvax--thread-line thread now)))
         (kremvax--insert-fold 'strangers strangers "%s from people you don't know" now)
         (kremvax--insert-fold 'muted muted "%s you muted" now))
        ((alist-get 'subscribed kremvax--threads)
         (insert (format "\nNo threads in %s yet.\n" name)))
        (t
         (insert (format "\nNo threads seen in %s yet.  " name)
                 (substitute-command-keys
                  "\\<kremvax-threads-mode-map>\\[kremvax-threads-toggle-subscription] subscribes to it, and the sync fetches its posts.\n"))))))))

(defun kremvax--threads-draw ()
  "Redraw this thread list from the local store."
  (setq kremvax--threads (kremvax--run "threads" kremvax--group))
  (kremvax--threads-render))

(defun kremvax-threads (group)
  "Show the threads in GROUP, whether you follow it or not.
Interactively, read its name, completing from the groups seen so far."
  (interactive (list (kremvax--read-group "Look into group: " t)))
  (kremvax--with-errors
    (kremvax--check-version)
    (let* ((name (format "*kremvax: %s*" (kremvax--clean-line group)))
           (old (get-buffer name))
           (buffer (get-buffer-create name)))
      (condition-case err
          (with-current-buffer buffer
            (unless (derived-mode-p 'kremvax-threads-mode)
              (kremvax-threads-mode))
            (setq kremvax--group group)
            (kremvax--threads-draw)
            (unless old
              (goto-char (point-min))
              (or (kremvax--next-line-where 'kremvax-unread-count 1)
                  (kremvax--next-line-where 'kremvax-thread 1))))
        (error
         (unless old
           (kill-buffer buffer))
         (signal (car err) (cdr err))))
      (pop-to-buffer-same-window buffer))))

(defun kremvax-groups-open ()
  "Show the threads in the group on this line."
  (interactive nil kremvax-groups-mode)
  (kremvax-threads (or (kremvax--group-at-point)
                       (user-error "No group on this line"))))

(defun kremvax-threads-open ()
  "Open the thread on this line, or open or close a folded part."
  (interactive nil kremvax-threads-mode)
  (let ((fold (get-text-property (line-beginning-position) 'kremvax-fold))
        (thread (get-text-property (line-beginning-position) 'kremvax-thread)))
    (cond
     (fold
      (setq kremvax--unfolded (if (memq fold kremvax--unfolded)
                                  (remq fold kremvax--unfolded)
                                (cons fold kremvax--unfolded)))
      (kremvax--threads-render))
     (thread
      (user-error "Reading a thread comes in phase 3; in a terminal, try: kremvax show %s"
                  (substring thread 0 8)))
     (t (user-error "No thread on this line")))))

(defun kremvax-threads-next-unread ()
  "Go to the next thread with posts you haven't read."
  (interactive nil kremvax-threads-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count 1)
    (message "No more threads with unread posts")))

(defun kremvax-threads-previous-unread ()
  "Go to the previous thread with posts you haven't read."
  (interactive nil kremvax-threads-mode)
  (unless (kremvax--next-line-where 'kremvax-unread-count -1)
    (message "No earlier threads with unread posts")))

(defun kremvax-threads-next ()
  "Go to the next thread."
  (interactive nil kremvax-threads-mode)
  (unless (kremvax--next-line-where 'kremvax-thread 1)
    (message "No more threads")))

(defun kremvax-threads-previous ()
  "Go to the previous thread."
  (interactive nil kremvax-threads-mode)
  (unless (kremvax--next-line-where 'kremvax-thread -1)
    (message "No earlier threads")))

(defun kremvax-threads-toggle-subscription ()
  "Subscribe to this thread list's group, or unsubscribe from it."
  (interactive nil kremvax-threads-mode)
  (if (alist-get 'subscribed kremvax--threads)
      (kremvax-unsubscribe kremvax--group)
    (kremvax-subscribe kremvax--group)))

(defun kremvax-threads-quit ()
  "Close this thread list and go back."
  (interactive nil kremvax-threads-mode)
  (quit-window t))

(provide 'kremvax)
;;; kremvax.el ends here
