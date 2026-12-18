;; -*- mode: emacs-lisp -*-
;; This file is loaded by Spacemacs at startup.
;; It must be stored in your home directory.

;;; I HATE this, but spacemacs does weird stuff with org when loading. Best case scenario is just load my tangled file and not forget to tangle it after meaningful changes.
;; (org-babel-load-file "~/dotfiles/spacemacs.org")
(load-file "~/spacemacs.el")

(defun dotspacemacs/emacs-custom-settings ()
  "Emacs custom settings.
This is an auto-generated function, do not modify its content directly, use
Emacs customize menu instead.
This function is called at the very end of Spacemacs initialization."
  (custom-set-variables
   ;; custom-set-variables was added by Custom.
   ;; If you edit it by hand, you could mess it up, so be careful.
   ;; Your init file should contain only one such instance.
   ;; If there is more than one, they won't work right.
   '(Linum-format "%7i ")
   '(age-default-identity "/Users/danielluna/.config/age/key.age")
   '(age-default-recipient
     '("age1fhmj750mg73shed3dj7lv0vq34nhwalhc0u2txcg4qw3a8ggv54q252dlv"))
   '(agent-shell-anthropic-default-session-mode-id "bypassPermissions")
   '(agent-shell-openai-default-session-mode-id "full-access")
   '(agent-shell-session-strategy 'prompt)
   '(ai-code-onboarding-seen t)
   '(ansi-color-faces-vector [default default default italic underline success warning])
   '(ansi-color-names-vector
     ["black" "red3" "ForestGreen" "yellow3" "blue" "magenta3" "DeepSkyBlue" "gray50"])
   '(ansi-term-color-vector
     [unspecified "#FFFFFF" "#d15120" "#5f9411" "#d2ad00" "#6b82a7" "#a66bab"
                  "#6b82a7" "#505050"] t)
   '(auth-source-save-behavior nil)
   '(avy-all-windows nil)
   '(avy-all-windows-alt t)
   '(avy-timeout-seconds 0.3)
   '(background-color "#202020")
   '(background-mode dark)
   '(beacon-color "#F8BBD0")
   '(calc-context-sensitive-enter t)
   '(claude-code-terminal-backend 'ghostel)
   '(compilation-message-face 'default)
   '(cua-global-mark-cursor-color "#2aa198")
   '(cua-normal-cursor-color "#657b83")
   '(cua-overwrite-cursor-color "#b58900")
   '(cua-read-only-cursor-color "#859900")
   '(cursor-color "#cccccc")
   '(cursor-type 'bar)
   '(default-frame-alist
     '((buffer-predicate . spacemacs/useful-buffer-p) (fullscreen . maximized)))
   '(diary-entry-marker 'font-lock-variable-name-face)
   '(dired-vc-rename-file t)
   '(docker-command "docker")
   '(docker-compose-command "docker-compose")
   '(docker-container-tramp-method "docker")
   '(elfeed-search-filter "@6-months-ago +unread -noisy")
   '(emms-mode-line-icon-color "#358d8d")
   '(emms-mode-line-icon-image-cache
     '(image :type xpm :ascent center :data
             "/* XPM */\12static char *note[] = {\12/* width height num_colors chars_per_pixel */\12\"    10   11        2            1\",\12/* colors */\12\". c #358d8d\",\12\"# c None s None\",\12/* pixels */\12\"###...####\",\12\"###.#...##\",\12\"###.###...\",\12\"###.#####.\",\12\"###.#####.\",\12\"#...#####.\",\12\"....#####.\",\12\"#..######.\",\12\"#######...\",\12\"######....\",\12\"#######..#\" };"))
   '(enh-ruby-check-syntax nil)
   '(erc-hide-list '("JOIN" "PART" "QUIT"))
   '(eshell-aliases-file "~/dotfiles/eshell/alias")
   '(evil-emacs-state-cursor '("#D50000" hbar) t)
   '(evil-escape-key-sequence "jk")
   '(evil-ex-substitute-global t)
   '(evil-insert-state-cursor '("#D50000" bar) t)
   '(evil-normal-state-cursor '("#F57F17" box) t)
   '(evil-visual-state-cursor '("#66BB6A" box) t)
   '(evil-want-Y-yank-to-eol nil)
   '(eww-auto-rename-buffer 'title)
   '(eww-restore-desktop t)
   '(fci-rule-character-color "#202020")
   '(fci-rule-color "#f6f0e1")
   '(flycheck-javascript-flow-args '("--respect-pragma"))
   '(foreground-color "#cccccc")
   '(fringe-mode 4 nil (fringe))
   '(global-rbenv-mode t)
   '(gnus-logo-colors '("#259ea2" "#adadad"))
   '(gnus-mode-line-image-cache
     '(image :type xpm :ascent center :data
             "/* XPM */\12static char *gnus-pointer[] = {\12/* width height num_colors chars_per_pixel */\12\"    18    13        2            1\",\12/* colors */\12\". c #358d8d\",\12\"# c None s None\",\12/* pixels */\12\"##################\",\12\"######..##..######\",\12\"#####........#####\",\12\"#.##.##..##...####\",\12\"#...####.###...##.\",\12\"#..###.######.....\",\12\"#####.########...#\",\12\"###########.######\",\12\"####.###.#..######\",\12\"######..###.######\",\12\"###....####.######\",\12\"###..######.######\",\12\"###########.######\" };") t)
   '(gptel-model 'gpt-6-sol)
   '(helm-completion-style 'emacs t)
   '(helm-ff-keep-cached-candidates nil)
   '(highlight-changes-colors '("#FD5FF0" "#AE81FF"))
   '(highlight-indent-guides-auto-enabled nil)
   '(highlight-parentheses-background-colors '("#e8fce8" "#c1e7f8" "#f8e8e8"))
   '(highlight-parentheses-colors '("#40883f" "#0287c8" "#b85c57"))
   '(highlight-symbol-colors
     '("#efe4da49afb1" "#cfc4e1acd08b" "#fe52c9e6b34e" "#dbb6d3c2dcf3"
       "#e183dee0b053" "#f944cc6dae47" "#d35fdac4e069"))
   '(highlight-symbol-foreground-color "#586e75")
   '(highlight-tail-colors
     '(("#3C3D37" . 0) ("#679A01" . 20) ("#4BBEAE" . 30) ("#1DB4D0" . 50)
       ("#9A8F21" . 60) ("#A75B00" . 70) ("#F309DF" . 85) ("#3C3D37" . 100)))
   '(hl-bg-colors
     '("#e1af4b" "#fb7640" "#ff6849" "#ff699e" "#8d85e7" "#74adf5" "#6ccec0"
       "#b3c34d"))
   '(hl-fg-colors
     '("#fdf6e3" "#fdf6e3" "#fdf6e3" "#fdf6e3" "#fdf6e3" "#fdf6e3" "#fdf6e3"
       "#fdf6e3"))
   '(hl-sexp-background-color "#1c1f26")
   '(ignored-local-variable-values
     '((web-mode-indent-style . 2) (web-mode-block-padding . 2)
       (web-mode-script-padding . 2) (web-mode-style-padding . 2)))
   '(indium-nodejs-inspect-brk t)
   '(initial-major-mode 'sql-mode)
   '(jdee-db-active-breakpoint-face-colors (cons "#F0F4FC" "#5d86b6"))
   '(jdee-db-requested-breakpoint-face-colors (cons "#F0F4FC" "#4F894C"))
   '(jdee-db-spec-breakpoint-face-colors (cons "#F0F4FC" "#B8C5DB"))
   '(justl-shell 'eat)
   '(linum-format " %7i ")
   '(magit-diff-expansion-threshold 5)
   '(magit-diff-use-overlays nil)
   '(magit-todos-keywords 'hl-todo-keyword-faces)
   '(main-line-color1 "#1E1E1E")
   '(main-line-color2 "#111111")
   '(main-line-separator-style 'chamfer)
   '(mastodon-auth-source-file "~/.authinfo.gpg")
   '(meta-agent-shell-start-function 'meta-agent-shell--start-agent)
   '(mini-frame-advice-functions '(read-from-minibuffer read-string))
   '(mini-frame-ignore-commands
     '(eval-expression "edebug-eval-expression" debugger-eval-expression evil-ex
                       yes-or-no-p swiper insert-char))
   '(native-comp-async-jobs-number 2)
   '(notmuch-search-line-faces
     '(("unread" :foreground "#aeee00") ("flagged" :foreground "#0a9dff")
       ("deleted" :foreground "#ff2c4b" :bold t)))
   '(nrepl-message-colors
     '("#CC9393" "#DFAF8F" "#F0DFAF" "#7F9F7F" "#BFEBBF" "#93E0E3" "#94BFF3"
       "#DC8CC3"))
   '(objed-cursor-color "#99324B")
   '(org-agenda-files '("~/org-agenda.org"))
   '(org-babel-load-languages '((ruby . t) (shell . t) (python . t) (emacs-lisp . t)))
   '(org-download-screenshot-method "screencapture -i %s")
   '(org-latex-classes
     '(("moderncv" "\\documentclass[12pt,a4paper,sans,unicode]{moderncv}"
        ("\\section{%s}" . "\\section*{%s}"))
       ("article" "\\documentclass[11pt]{article}"
        ("\\section{%s}" . "\\section*{%s}")
        ("\\subsection{%s}" . "\\subsection*{%s}")
        ("\\subsubsection{%s}" . "\\subsubsection*{%s}")
        ("\\paragraph{%s}" . "\\paragraph*{%s}")
        ("\\subparagraph{%s}" . "\\subparagraph*{%s}"))
       ("report" "\\documentclass[11pt]{report}" ("\\part{%s}" . "\\part*{%s}")
        ("\\chapter{%s}" . "\\chapter*{%s}") ("\\section{%s}" . "\\section*{%s}")
        ("\\subsection{%s}" . "\\subsection*{%s}")
        ("\\subsubsection{%s}" . "\\subsubsection*{%s}"))
       ("book" "\\documentclass[11pt]{book}" ("\\part{%s}" . "\\part*{%s}")
        ("\\chapter{%s}" . "\\chapter*{%s}") ("\\section{%s}" . "\\section*{%s}")
        ("\\subsection{%s}" . "\\subsection*{%s}")
        ("\\subsubsection{%s}" . "\\subsubsection*{%s}"))))
   '(org-log-into-drawer t)
   '(org-src-block-faces
     '(("emacs-lisp" (:background "#F0FFF0")) ("dot" (:foreground "gray50"))))
   '(org-src-tab-acts-natively t)
   '(org-structure-template-alist
     '(("I" . "ai :image") ("i" . "ai") ("n" . "notes") ("a" . "export ascii")
       ("c" . "center") ("C" . "comment") ("e" . "example") ("E" . "export")
       ("h" . "export html") ("l" . "export latex") ("q" . "quote") ("s" . "src")
       ("v" . "verse")))
   '(package-selected-packages
     '(play-crystal inf-crystal flycheck-crystal crystal-mode ameba nov mocha pmd
                    flycheck-package package-lint indium sourcemap orgit org-brain
                    evil-org yarn-mode tide nvm rufo toml-mode racer flycheck-rust
                    cargo rust-mode sayid password-generator impatient-mode
                    godoctor flycheck-bashate evil-lion dante company-php
                    ac-php-core xcscope powershell elfeed-org winum
                    white-sand-theme symon string-inflection rebecca-theme realgud
                    test-simple loc-changes load-relative magithub ghub+ s
                    magit-popup git-commit with-editor apiwrap ghub madhat2r-theme
                    go-rename fuzzy flymd flycheck-credo emoji-cheat-sheet-plus
                    doom-themes all-the-icons memoize font-lock+ company-lua
                    company-emoji browse-at-remote dockerfile-mode docker tablist
                    docker-tramp dash async company-ansible markdown-mode
                    markdown-mode+ eziam-theme ox-reveal vi-tilde-fringe
                    evil-nerd-commenter zonokai-theme znc zenburn-theme
                    zen-and-art-theme zeal-at-point yapfify yaml-mode yagist
                    xterm-color x86-lookup x-path-walker wsd-mode ws-butler
                    window-numbering which-key web-mode web-beautify
                    volatile-highlights vimrc-mode vagrant-tramp vagrant uuidgen
                    use-package underwater-theme ujelly-theme twilight-theme
                    twilight-bright-theme twilight-anti-bright-theme
                    tronesque-theme tramp-term toxi-theme toc-org tao-theme
                    tangotango-theme tango-plus-theme tango-2-theme tagedit
                    sunny-day-theme suggest sublime-themes subatomic256-theme
                    subatomic-theme sql-indent spacemacs-theme spaceline
                    spacegray-theme sourcerer-theme soothe-theme sonic-pi
                    solarized-theme soft-stone-theme soft-morning-theme
                    soft-charcoal-theme smyx-theme smeargle slime-company
                    slim-mode slack shen-mode shen-elisp shell-pop seti-theme
                    selectric-mode scss-mode sage-shell-mode rvm ruby-tools
                    ruby-test-mode ruby-refactor rubocop robe reverse-theme
                    restclient-helm restart-emacs reek rbenv ranger rainbow-mode
                    rainbow-identifiers rainbow-delimiters railscasts-theme
                    racket-mode quelpa pyvenv pytest pylint pyenv-mode py-isort
                    py-autopep8 purple-haze-theme pug-mode professional-theme
                    prodigy planet-theme plan9-theme pivotal-tracker
                    pip-requirements phpunit phpcbf php-extras php-auto-yasnippets
                    phoenix-dark-pink-theme phoenix-dark-mono-theme persp-mode
                    pastels-on-dark-theme paredit-menu paradox ox-jira ox-gfm
                    organic-green-theme org-projectile org-present org-pomodoro
                    org-download org-bullets open-junk-file omtose-phellack-theme
                    oldlace-theme occidental-theme obsidian-theme ob-restclient
                    noctilux-theme niflheim-theme neotree nasm-mode naquadah-theme
                    mustang-theme mu4e-maildirs-extension mu4e-alert move-text
                    monokai-theme monochrome-theme molokai-theme moe-theme
                    mmm-mode minitest minimal-theme meme material-theme
                    markdown-toc majapahit-theme magit-gitflow magit-gh-pulls
                    lush-theme lua-mode lorem-ipsum livid-mode live-py-mode
                    linum-relative link-hint light-soap-theme lfe-mode
                    less-css-mode labburn-theme json-mode js2-refactor js-doc
                    jinja2-mode jedi-direx jbeans-theme jazz-theme ir-black-theme
                    intero insert-shebang inkpot-theme info+ indent-guide
                    ido-vertical-mode hy-mode hungry-delete htmlize howdoi
                    hlint-refactor hl-todo hindent highlight-parentheses
                    highlight-numbers highlight-indentation hide-comnt
                    heroku-theme hemisu-theme help-fns+ helm-themes helm-swoop
                    helm-pydoc helm-purpose helm-projectile helm-mt
                    helm-mode-manager helm-make helm-hoogle helm-gitignore
                    helm-flx helm-descbinds helm-dash helm-css-scss helm-company
                    helm-c-yasnippet helm-ag hc-zenburn-theme haskell-snippets
                    haml-mode gruvbox-theme gruber-darker-theme grandshell-theme
                    gotham-theme google-translate golden-ratio go-guru go-eldoc
                    gnuplot gmail-message-mode github-search github-clone
                    github-browse-file gitconfig-mode gitattributes-mode
                    git-timemachine git-messenger git-link git-gutter-fringe
                    git-gutter-fringe+ gist gh-md geiser geeknote gandalf-theme
                    fuel flycheck-pos-tip flycheck-mix flycheck-haskell flx-ido
                    flatui-theme flatland-theme fish-mode firebelly-theme
                    fill-column-indicator feature-mode farmhouse-theme
                    fancy-battery eyebrowse exercism exec-path-from-shell
                    evil-visualstar evil-visual-mark-mode evil-unimpaired
                    evil-tutor evil-snipe evil-search-highlight-persist evil-rails
                    evil-quickscope evil-paredit evil-numbers evil-mc evil-matchit
                    evil-magit evil-lisp-state evil-indent-plus evil-iedit-state
                    evil-extra-operator evil-exchange evil-escape evil-embrace
                    evil-ediff evil-easymotion evil-commentary evil-cleverparens
                    evil-args evil-anzu espresso-theme eshell-z
                    eshell-prompt-extras esh-help erlang erc-yt erc-view-log
                    erc-social-graph erc-image erc-hl-nicks enh-ruby-mode
                    engine-mode emmet-mode elisp-slime-nav elfeed-web
                    elfeed-goodies editorconfig edit-server dumb-jump drupal-mode
                    dracula-theme django-theme disaster diff-hl define-word
                    debbugs darktooth-theme darkokai-theme darkmine-theme
                    darkburn-theme dark-mint-theme dakrone-theme dactyl-mode
                    cython-mode cyberpunk-theme csv-mode company-web company-tern
                    company-statistics company-shell company-restclient
                    company-quickhelp company-go company-ghci company-ghc
                    company-cabal company-c-headers company-anaconda
                    common-lisp-snippets column-enforce-mode
                    color-theme-sanityinc-tomorrow color-theme-sanityinc-solarized
                    color-identifiers-mode coffee-mode cmm-mode cmake-mode
                    clues-theme clojure-snippets clj-refactor clean-aindent-mode
                    clang-format cider-eval-sexp-fu chruby cherry-blossom-theme
                    busybee-theme bundler bubbleberry-theme
                    birds-of-paradise-plus-theme badwolf-theme auto-yasnippet
                    auto-highlight-symbol auto-compile ascii apropospriate-theme
                    anti-zenburn-theme ansible-doc ansible ample-zen-theme
                    ample-theme alect-themes alchemist aggressive-indent
                    afternoon-theme adaptive-wrap ace-window ace-link
                    ace-jump-helm-line ac-ispell 0xc))
   '(package-vc-selected-packages
     '((agent-shell-macext :url "https://github.com/cxa/agent-shell-macext")))
   '(paradox-automatically-star t)
   '(paradox-github-token t)
   '(pdf-view-midnight-colors '("#DCDCCC" . "#383838"))
   '(persistent-scratch-backup-directory "~/persistent-scratch-backups/")
   '(pi-coding-agent-executable '("omp"))
   '(pi-coding-agent-grammar-declined-set
     '(python javascript typescript tsx bash json yaml c cpp rust go ruby css html
              java lua toml cmake dockerfile c-sharp clojure elixir haskell heex
              kotlin gomod php scala))
   '(pi-coding-agent-project-trust-policy 'default)
   '(pos-tip-background-color "#F1EBDD")
   '(pos-tip-foreground-color "#272822")
   '(powerline-color1 "#1E1E1E")
   '(powerline-color2 "#111111")
   '(prettier-js-command "prettierd")
   '(rmh-elfeed-org-files
     '("~/dotfiles/elfeed.org" "~/dotfiles/elfeed_private.org.gpg"))
   '(rspec-command-options "--format documentation --require pry-rescue/rspec")
   '(rspec-spec-command "rspec")
   '(rspec-use-spring-when-possible nil)
   '(rubocop-autocorrect-command
     "rubocop -a $(ruby \"$DOTFILES_DIR/rubocop/require_all.rb\") --config ~/.config/rubocop/config.yml  --format emacs")
   '(rubocop-prefer-system-executable t)
   '(ruby-rubocop-use-bundler nil)
   '(rustic-ansi-faces
     ["#282c34" "#ff6c6b" "#98be65" "#ECBE7B" "#51afef" "#c678dd" "#46D9FF" "#bbc2cf"])
   '(safe-local-variable-values
     '((eval progn
             (dcl/add-sql-connections-from-env
              '(("PGSYNC_READER_DB_URL" . "follower_db")
                ("BB_ATTENDANCE_DUMP_DB" . "bb_attendance_dump-temp_db")
                ("LOCAL_DB" . "vagrant-dashboard")))
             (dcl/add-sql-connections-from-pg-service))
       (eval progn
             (defun vagrant-devenv-api--bundle-command-advice (orig-fn cmd)
               "Wrap bundle-command to run inside the Vagrant container.\12When called with a prefix argument (C-u), prompt whether to use Vagrant."
               (let ((vagrantfile-dir (dcl/vagrant-dir)))
                 (if
                     (and vagrantfile-dir
                          (or (not current-prefix-arg)
                              (y-or-n-p "Run inside Vagrant? ")))
                     (let*
                         ((rel-path
                           (dcl/vagrant-relative-path
                            (locate-dominating-file default-directory "Gemfile")))
                          (default-directory vagrantfile-dir)
                          (vagrant-cmd
                           (format
                            "vagrant ssh -c \"cd %s && direnv exec . %s\"%s"
                            (shell-quote-argument rel-path)
                            (replace-regexp-in-string "\"" "\\\\\"" cmd)
                            (vagrant-devenv--send-env-args))))
                       (funcall orig-fn vagrant-cmd))
                   (funcall orig-fn cmd))))
             (advice-add 'bundle-command :around
                         #'vagrant-devenv-api--bundle-command-advice))
       (eval progn
             (defun vagrant-devenv-api--rspec-vagrant-wrapper-advice
                 (orig-fn command)
               "Inject direnv exec . into rspec command inside Vagrant."
               (if (rspec-vagrant-p)
                   (format "vagrant ssh -c 'cd %s; direnv exec . %s'%s"
                           (shell-quote-argument rspec-vagrant-cwd) command
                           (vagrant-devenv--send-env-args))
                 (funcall orig-fn command)))
             (advice-add 'rspec--vagrant-wrapper :around
                         #'vagrant-devenv-api--rspec-vagrant-wrapper-advice))
       (eval setq projectile-rails-custom-console-command
             (let
                 ((rel-path
                   (dcl/vagrant-relative-path
                    (locate-dominating-file default-directory "Gemfile"))))
               (format
                "vagrant ssh -c \"cd %s && direnv exec . bundle exec rails c\"%s"
                (shell-quote-argument rel-path) (vagrant-devenv--send-env-args))))
       (eval defun vagrant-devenv--send-env-args nil
             "Return `vagrant ssh' args forwarding the variables `use_age' decrypted.\12AGE_ENV_VARS holds their names; SendEnv carries the values in the ssh\12environment, keeping them out of ps and compile buffers."
             (envrc-mode 1)
             (let ((names (split-string (or (getenv "AGE_ENV_VARS") ""))))
               (if names
                   (concat " -- "
                           (mapconcat
                            (lambda (name)
                              (concat "-o SendEnv=" (shell-quote-argument name)))
                            names " "))
                 "")))
       (eval setq-local robe-port
             (or (progn (envrc-mode 1) (getenv "ROBE_PORT")) "33315"))
       (eval setq-local robe-port (or (getenv "ROBE_PORT") "33315"))
       (robe-port or (getenv "ROBE_PORT") "33315")
       (eval progn
             (dcl/add-sql-connections-from-env
              '(("STAGING_DB_URL" . "staging_db")
                ("PGSYNC_READER_DB_URL" . "follower_db")
                ("LOCAL_DUMP_DB" . "vagrant-dump")
                ("LOCAL_DB" . "vagrant-dashboard"))))
       (eval progn
             (dcl/add-sql-connections-from-env
              '(("PGSYNC_READER_DB_URL" . "follower_db")
                ("BB_ATTENDANCE_DUMP_DB" . "bb_attendance_dump-temp_db")
                ("LOCAL_DB" . "vagrant-dashboard"))))
       (eval progn
             (defun vagrant-devenv-api--bundle-command-advice (orig-fn cmd)
               "Wrap bundle-command to run inside the Vagrant container.\12When called with a prefix argument (C-u), prompt whether to use Vagrant."
               (let ((vagrantfile-dir (dcl/vagrant-dir)))
                 (if
                     (and vagrantfile-dir
                          (or (not current-prefix-arg)
                              (y-or-n-p "Run inside Vagrant? ")))
                     (let*
                         ((rel-path
                           (dcl/vagrant-relative-path
                            (locate-dominating-file default-directory "Gemfile")))
                          (default-directory vagrantfile-dir)
                          (vagrant-cmd
                           (format "vagrant ssh -c \"cd %s && direnv exec . %s\""
                                   (shell-quote-argument rel-path)
                                   (replace-regexp-in-string "\"" "\\\\\"" cmd))))
                       (funcall orig-fn vagrant-cmd))
                   (funcall orig-fn cmd))))
             (advice-add 'bundle-command :around
                         #'vagrant-devenv-api--bundle-command-advice))
       (eval progn
             (defun vagrant-devenv-api--bundle-command-advice (orig-fn cmd)
               "Wrap bundle-command to run inside the Vagrant container.\12When called with a prefix argument (C-u), prompt whether to use Vagrant."
               (let ((vagrantfile-dir (dcl/vagrant-dir)))
                 (if
                     (and vagrantfile-dir
                          (or (not current-prefix-arg)
                              (y-or-n-p "Run inside Vagrant? ")))
                     (let*
                         ((rel-path
                           (dcl/vagrant-relative-path
                            (locate-dominating-file default-directory "Gemfile")))
                          (default-directory vagrantfile-dir)
                          (vagrant-cmd
                           (format "vagrant ssh -c \"cd %s && %s\""
                                   (shell-quote-argument rel-path)
                                   (replace-regexp-in-string "\"" "\\\\\"" cmd))))
                       (funcall orig-fn vagrant-cmd))
                   (funcall orig-fn cmd))))
             (advice-add 'bundle-command :around
                         #'vagrant-devenv-api--bundle-command-advice))
       (eval dcl/add-sql-connections-from-env
             '(("PGSYNC_READER_DB_URL" . "follower_db")
               ("LOCAL_DB" . "vagrant-dashboard")))
       (eval progn
             (defun vagrant-devenv-api--irb-needs-nomultiline-p-advice
                 (orig-fn &rest args)
               "Skip `inf-ruby--irb-needs-nomultiline-p' unless using IRB (ruby/yarv)."
               (if (member inf-ruby-default-implementation '("ruby" "yarv"))
                   (apply orig-fn args)
                 nil))
             (advice-add 'inf-ruby--irb-needs-nomultiline-p :around
                         #'vagrant-devenv-api--irb-needs-nomultiline-p-advice))
       (eval progn
             (defun vagrant-devenv--translate-robe-path (file)
               "Translate a Vagrant VM file path to the corresponding host path.\12Uses `robe-vagrant-path-mappings' alist to find a matching prefix."
               (if
                   (and (boundp 'robe-vagrant-path-mappings)
                        robe-vagrant-path-mappings)
                   (let ((mappings robe-vagrant-path-mappings) (result file))
                     (while mappings
                       (let*
                           ((mapping (car mappings)) (vm-prefix (car mapping))
                            (host-prefix (cdr mapping)))
                         (when (string-prefix-p vm-prefix file)
                           (setq result
                                 (concat host-prefix
                                         (substring file (length vm-prefix)))
                                 mappings nil)))
                       (setq mappings (cdr mappings)))
                     result)
                 file))
             (defun vagrant-devenv--robe-doc-format-file-name-advice
                 (orig-fn file)
               "Translate VM path to host path before formatting for robe-doc display."
               (funcall orig-fn (vagrant-devenv--translate-robe-path file)))
             (advice-add 'robe-doc-format-file-name :around
                         #'vagrant-devenv--robe-doc-format-file-name-advice)
             (defun vagrant-devenv--robe-find-file-advice
                 (orig-fn file &rest args)
               "Translate VM path to host path before opening the file."
               (apply orig-fn (vagrant-devenv--translate-robe-path file) args))
             (advice-add 'robe-find-file :around
                         #'vagrant-devenv--robe-find-file-advice))
       (robe-vagrant-path-mappings
        ("/vagrant/api/" . "/Users/danielluna/Projects/vagrant-devenv/api/")
        ("/vagrant/frontend/"
         . "/Users/danielluna/Projects/vagrant-devenv/frontend/"))
       (eval progn
             (defun vagrant-devenv-api--rspec-vagrant-wrapper-advice
                 (orig-fn command)
               "Inject direnv exec . into rspec command inside Vagrant."
               (if (rspec-vagrant-p)
                   (format "vagrant ssh -c 'cd %s; direnv exec . %s'"
                           (shell-quote-argument rspec-vagrant-cwd) command)
                 (funcall orig-fn command)))
             (advice-add 'rspec--vagrant-wrapper :around
                         #'vagrant-devenv-api--rspec-vagrant-wrapper-advice))
       (eval progn
             (defun vagrant-devenv-api--rspec-vagrant-p-advice (orig-fn)
               "Look for Vagrantfile in parent directories, not just project root."
               (and rspec-use-vagrant-when-possible (dcl/vagrant-dir)))
             (advice-add 'rspec-vagrant-p :around
                         #'vagrant-devenv-api--rspec-vagrant-p-advice))
       (eval setq rspec-vagrant-cwd
             (dcl/vagrant-relative-path
              (locate-dominating-file default-directory "Gemfile")))
       (rspec-use-vagrant-when-possible . t)
       (eval setq inf-ruby-breakpoint-pattern
             "\\[[0-9]+\\] [a-z0-9_-]+(\\(?:#<[^>]+>\\|[A-Za-z0-9_:]+\\))> *")
       (eval setq inf-ruby-prompt-pattern
             (concat "\\(" "^\\([[0-9]+] \\)?" "\\(?:" "[a-z0-9_-]+([a-z0-9_-]+)"
                     "\\|" "irb([^)]+)" "\\|" "\\(?:[Pp]ry ?\\)([^)]+)" "\\)"
                     " ?[0-9:]* ?[\\]>*\"'/`] *" "\\)"))
       (eval setq inf-ruby-first-prompt-pattern
             (concat "\\(" "^\\([[0-9]+] \\)?" "\\(?:" "[a-z0-9_-]+([a-z0-9_-]+)"
                     "\\|" "irb([^)]+)" "\\|" "\\(?:[Pp]ry ?\\)([^)]+)" "\\)"
                     " ?[0-9:]* ?> *" "\\)"))
       (robe-port . "33315") (robe-ruby-path . "/vagrant/.robe-lib")
       (eval setq projectile-rails-custom-console-command
             (let
                 ((rel-path
                   (dcl/vagrant-relative-path
                    (locate-dominating-file default-directory "Gemfile"))))
               (format
                "vagrant ssh -c \"cd %s && direnv exec . bundle exec rails c\""
                (shell-quote-argument rel-path))))
       (eval progn
             (dcl/add-sql-connections-from-env
              '(("STAGING_DB_URL" . "staging_db")
                ("PGSYNC_READER_DB_URL" . "follower_db")
                ("LOCAL_DB" . "vagrant-dashboard"))))
       (eval progn
             (dcl/add-sql-connections-from-env
              '(("PGSYNC_READER_DB_URL" . "follower_db")
                ("LOCAL_DB" . "vagrant-dashboard"))))
       (typescript-backend . tide) (typescript-backend . lsp)
       (javascript-backend . tide) (javascript-backend . tern)
       (javascript-backend . lsp)))
   '(session-use-package t nil (session))
   '(smartrep-mode-line-active-bg (solarized-color-blend "#859900" "#eee8d5" 0.2))
   '(sml/active-background-color "#98ece8")
   '(sml/active-foreground-color "#424242")
   '(sml/inactive-background-color "#4fa8a8")
   '(sml/inactive-foreground-color "#424242")
   '(sqlformat-command 'pgformatter)
   '(straight-current-profile 'spacemacs)
   '(straight-profiles
     '((spacemacs . "spacemacs-straight.el") (nil . "default.el")))
   '(tabbar-background-color "#ffffffffffff")
   '(term-default-bg-color "#fdf6e3")
   '(term-default-fg-color "#657b83")
   '(tetris-x-colors
     [[229 192 123] [97 175 239] [209 154 102] [224 108 117] [152 195 121]
      [198 120 221] [86 182 194]])
   '(tls-checktrust t)
   '(treemacs-width 70)
   '(trust-manager-trust-alist
     '(("/Users/danielluna/Projects/" . t)
       ("/Users/danielluna/.emacs.spacemacs/" . t)
       ("/Users/danielluna/Projects/vagrant-devenv/api/" . t)
       ("/Users/danielluna/Projects/vagrant-devenv/frontend/" . t)
       ("/Users/danielluna/ghq/github.com/dcluna/dotfiles/" . t)))
   '(undo-tree-auto-save-history t)
   '(use-dialog-box nil)
   '(user-mail-address "dancluna@gmail.com")
   '(vc-annotate-background "#f6f0e1")
   '(vc-annotate-background-mode nil)
   '(vc-annotate-color-map
     '((20 . "#e43838") (40 . "#f71010") (60 . "#ab9c3a") (80 . "#9ca30b")
       (100 . "#ef8300") (120 . "#958323") (140 . "#1c9e28") (160 . "#3cb368")
       (180 . "#028902") (200 . "#008b45") (220 . "#077707") (240 . "#259ea2")
       (260 . "#358d8d") (280 . "#0eaeae") (300 . "#2c53ca") (320 . "#0000ff")
       (340 . "#0505cc") (360 . "#a020f0")))
   '(vc-annotate-very-old-color "#a020f0")
   '(weechat-color-list
     (unspecified "#272822" "#3C3D37" "#F70057" "#F92672" "#86C30D" "#A6E22E"
                  "#BEB244" "#E6DB74" "#40CAE4" "#66D9EF" "#FB35EA" "#FD5FF0"
                  "#74DBCD" "#A1EFE4" "#F8F8F2" "#F8F8F0"))
   '(when
        (or (not (boundp 'ansi-term-color-vector))
            (not (facep (aref ansi-term-color-vector 0)))))
   '(winum-scope 'frame-local)
   '(woman-manpath
     '("/usr/man" "/usr/share/man" "/usr/local/share/man" ("/bin" . "/usr/share/man")
       ("/usr/bin" . "/usr/share/man") ("/sbin" . "/usr/share/man")
       ("/usr/sbin" . "/usr/share/man") ("/usr/local/bin" . "/usr/local/man")
       ("/usr/local/bin" . "/usr/local/share/man")
       ("/usr/local/sbin" . "/usr/local/man")
       ("/usr/local/sbin" . "/usr/local/share/man")
       ("/usr/X11R6/bin" . "/usr/X11R6/man") ("/usr/bin/X11" . "/usr/X11R6/man")
       ("/usr/games" . "/usr/share/man") ("/opt/bin" . "/opt/man")
       ("/opt/sbin" . "/opt/man")))
   '(woman-path
     '("/home/dancluna/.rvm/gems/ruby-2.3.1/gems/bundler-1.13.6/man"))
   '(xterm-color-names
     ["#eee8d5" "#dc322f" "#859900" "#b58900" "#268bd2" "#d33682" "#2aa198" "#073642"])
   '(xterm-color-names-bright
     ["#fdf6e3" "#cb4b16" "#93a1a1" "#839496" "#657b83" "#6c71c4" "#586e75" "#002b36"])
   '(yas-snippet-dirs
     '("~/yasnippets" "~/.emacs.d/private/snippets/" yas-installed-snippets-dir
       "~/.emacs.d/layers/+completion/auto-completion/local/snippets")))
  (custom-set-faces
   ;; custom-set-faces was added by Custom.
   ;; If you edit it by hand, you could mess it up, so be careful.
   ;; Your init file should contain only one such instance.
   ;; If there is more than one, they won't work right.
   '(default ((t (:background nil)))))
  )
