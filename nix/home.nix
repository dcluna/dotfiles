{ config, lib, pkgs, tmux35pkgs, jjPkgs, jscpdPkgs, ... }:

let
  # extraNodePackages = import ./node/default.nix {};
  dotfiles = "${config.home.homeDirectory}/ghq/github.com/dcluna/dotfiles";
  mkSymlink = path: config.lib.file.mkOutOfStoreSymlink "${dotfiles}/${path}";
  # Building jscpd from source fails on aarch64-darwin (the pulp crate), so use
  # the prebuilt binary jscpd publishes to npm; it only links system frameworks.
  jscpd = if pkgs.stdenv.hostPlatform.isDarwin then pkgs.stdenvNoCC.mkDerivation rec {
    pname = "jscpd";
    version = "5.4.1";

    src = pkgs.fetchurl {
      url = "https://registry.npmjs.org/jscpd-darwin-arm64/-/jscpd-darwin-arm64-${version}.tgz";
      hash = "sha256-yv24TJNF0HkOSiKXeJz+sWrJOUQvMixJpUlhRoyJWv8=";
    };

    installPhase = "install -Dm755 bin/jscpd $out/bin/jscpd";
  } else jscpdPkgs.default;
  claudesquad = pkgs.buildGoModule rec {
    pname = "claude-squad";
    version = "1.0.8";

    src = pkgs.fetchFromGitHub {
      owner = "smtg-ai";
      repo = "claude-squad";
      tag = "v${version}";
      hash = "sha256-mzW9Z+QN4EQ3JLFD3uTDT2/c+ZGLzMqngl3o5TVBZN0=";
    };

    vendorHash = "sha256-BduH6Vu+p5iFe1N5svZRsb9QuFlhf7usBjMsOtRn2nQ=";
  };
  oauth2c-raw = pkgs.buildGoModule {
    pname = "oauth2c";
    version = "0-unstable-token-response-extra-fields";

    src = pkgs.fetchFromGitHub {
      owner = "SecureAuthCorp";
      repo = "oauth2c";
      rev = "token-response-extra-fields";
      hash = "sha256-9oTCfOhFGngWhZ+1FGB17p78IxU4LyvI4J5C4bYsYfM=";
    };

    vendorHash = "sha256-ivxir80E7Gs/oYJ2BkVHyT3xw0aUI837pD7b1D5v5eE=";

    # Upstream checks call a live OAuth service with an expired bundled mTLS certificate.
    doCheck = false;
  };
in
{
  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  home.username = "danielluna";
  # home.username = "dcluna";
  # home.homeDirectory = "/Users/danielluna";
  # home.homeDirectory = "/home/daniel.luna";
  home.homeDirectory = if pkgs.stdenv.hostPlatform.isDarwin then "/Users/${config.home.username}" else "/home/${config.home.username}";

  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "23.11"; # Please read the comment before changing.

  home.packages = [
    pkgs.zoxide
    pkgs.curlie
    (pkgs.visidata.overrideAttrs(super: rec { propagatedBuildInputs = super.propagatedBuildInputs ++ [pkgs.python3Packages.pyarrow]; }))
    # pkgs.xsv
    pkgs.lazydocker
    pkgs.pspg
    pkgs.lnav
    # pkgs.pqrs
    pkgs.wget
    # pkgs.gnupg
    # pkgs.pgmetrics
    # pkgs.spotify-tui
    pkgs.hledger
    pkgs.ledger
    pkgs.asciinema
    pkgs.csvkit
    pkgs.direnv
    pkgs.rage
    pkgs.htop
    pkgs.httpie
    pkgs.jq
    pkgs.neovim
    pkgs.parallel
    pkgs.pigz
    pkgs.radare2
    pkgs.ripgrep
    pkgs.xan
    pkgs.k9s
    pkgs.kubectx
    pkgs.rbspy
    pkgs.stern
    pkgs.llm
    pkgs.mcfly
    pkgs.ticker
    pkgs.yamllint
    pkgs.radare2
    pkgs.fx
    pkgs.atuin
    pkgs.asciinema
    pkgs.angle-grinder
    pkgs.lazygit
    pkgs.gitu
    pkgs.curl
    pkgs.usql
    pkgs.zoxide
    pkgs.zplug
    pkgs.antigen
    pkgs.octosql
    pkgs.universal-ctags
    pkgs.imgcat
    pkgs.ghq
    pkgs.yq
    pkgs.starship
    pkgs.exercism
    pkgs.jaq
    pkgs.heroku
    pkgs.btop
    pkgs.pgformatter
    pkgs.smug
    pkgs.gitui
    pkgs.zellij
    pkgs.prettierd
    pkgs.gnugrep
    pkgs.toxiproxy
    pkgs.trippy
    pkgs.gptcommit
    # extraNodePackages.opencommit
    # pkgs.newsboat
    pkgs.pgcenter
    pkgs.awscli2
    pkgs.toot
    # pkgs.tmuxinator
    tmux35pkgs.tmux
    # (pkgs.tmux.overrideAttrs (super: rec {version = "3.5";})
    # pkgs.ast-grep
    (pkgs.ffmpeg.override {withWebp = true;})
    (pkgs.imagemagick.override {libwebpSupport = true;})
    pkgs.redis
    pkgs.mise
    pkgs.mitmproxy
    pkgs.entr
    pkgs.bore-cli
    pkgs.rustywind
    pkgs.circleci-cli
    pkgs.git-who
    pkgs.google-cloud-sdk
    # pkgs.wireproxy
    pkgs.gnuplot
    pkgs.watchman
    pkgs.lefthook
    pkgs.just
    # pkgs.codex
    pkgs.gh
    pkgs.opencode
    claudesquad
    pkgs.somo
    pkgs.difftastic
    pkgs.mergiraf
    pkgs.fzf
    pkgs.ast-grep
    pkgs.bat
    pkgs.doggo
    pkgs.netlify-cli
    pkgs.sentry-cli
    oauth2c-raw
    pkgs.pandoc
    jjPkgs.jujutsu
    pkgs.pi-coding-agent
    pkgs.papertrail
    pkgs.sqlfluff
    jscpd
  ] ++ lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
    pkgs.rufo
    pkgs.pgsync
  ];

  home.file = {
    "persistent-scratch-backups/.keep".text = "";

    # Per-user config: macOS upgrades reset /etc/nix/nix.conf, which only keeps
    # daemon settings (build-users-group).
    ".config/nix/nix.conf".text = ''
      experimental-features = nix-command flakes
    '';


    # ".config/nixpkgs/home.nix".source = ./nix/home.nix;
    # ".config/home-manager/home.nix".source = $HOME/dotfiles/nix/home.nix;
    # ".zshrc".source = ./.zshrc;
    ".psqlrc".source = mkSymlink ".psqlrc";
    ".mutineer.yml".source = mkSymlink ".mutineer.yml";
    ".irbrc".source = ../.irbrc;
    ".pryrc".source = ../.pryrc;
    ".railsrc".source = ../.railsrc;
    ".visidatarc".source = mkSymlink ".visidatarc";
    ".emacs-profiles.el".source = mkSymlink ".emacs-profiles.el";
    ".emacs-profile".source = mkSymlink ".emacs-profile";
    ".spacemacs".source = mkSymlink ".spacemacs";
    "spacemacs.el".source = mkSymlink "spacemacs.el";
    "spacemacs-user-config.el".source = mkSymlink "spacemacs-user-config.el";
    ".claude/CLAUDE.md".source = mkSymlink ".claude/CLAUDE.md";
    ".claude/skills" = {
      source = mkSymlink ".claude/skills";
    };
    ".omp/agent/AGENTS.md" = {
      source = mkSymlink "homeroom/OMP.md";
      force = true;
    };
    ".config/zellij/config.kdl".source = ../zellij-config.kdl;
    ".config/gptcommit/config.toml".source = ../gptcommit/config.toml;
    ".bin/gptcommithook".source = ../gptcommit/gptcommithook;
    ".bin/tmux-agent-run".source = mkSymlink ".claude/skills/tmux-tty/scripts/tmux-agent-run";
    ".bin/check-no-specs-in-app".source = mkSymlink "homeroom/scripts/check-no-specs-in-app.sh";
    ".bin/check-plan-exists".source = mkSymlink "homeroom/scripts/check-plan-exists.sh";
    ".bin/check-plan-coverage".source = mkSymlink "homeroom/scripts/check-plan-coverage.sh";
    ".bin/check-no-plan-exists".source = mkSymlink "homeroom/scripts/check-no-plan-exists.sh";
    ".bin/plan-doc-mode".source = mkSymlink "homeroom/scripts/plan-doc-mode.sh";
    ".bin/ci-check-stack".source = mkSymlink "homeroom/scripts/ci-check-stack.sh";
    ".bin/reproduce_failure.rb".source = mkSymlink "homeroom/scripts/reproduce_failure.rb";
    ".stCommitMsg".text = "";
    ".zsh-confs" = {
      source = ../.zsh-confs;
      recursive = true;
    };
    ".bashrc.d/mise.sh".source = ../mise.bash;
    ".bashrc.d/direnv.sh".source = ../direnv.bash;
    ".config/direnv/direnvrc".source = mkSymlink "direnv/direnvrc";
    ".bin/age-keychain".source = mkSymlink "direnv/age-keychain";
    ".bashrc.d/atuin.sh".source = ../atuin.bash;
    ".bashrc.d/emacs.sh".source = ../emacs.bash;
    ".opencode.json".source = ../opencode/opencode.json;
    ".config/rubocop/config.yml".source = mkSymlink "rubocop/config.yml";
    ".sqlfluff".source = mkSymlink ".sqlfluff";
    ".config/jj/conf.d/revset-aliases.toml".source = mkSymlink "jj/revset-aliases.toml";
    ".config/jj/conf.d/signing.toml".source = mkSymlink "jj/signing.toml";
    # ".claude-code-router/config.json".source = ./claudecode/router.json;

    # ".tmux/plugins/tpm" = {
    #   source = builtins.fetchGit {
    #     url = "git@github.com:tmux-plugins/tpm.git";
    #     # owner = "tmux-plugins";
    #     # repo = "tpm";
    #     rev = "99469c4a9b1ccf77fade25842dc7bafbc8ce9946";
    #     # sha256 = "hW8mfwB8F9ZkTQ72WQp/1fy8KL1IIYMZBtZYIwZdMQc=";
    #   };
    # };
    # ".tmux" = {
    #   source = builtins.fetchGit {
    #     url = "git@github.com:gpakosz/.tmux.git";
    #     ref = "master";
    #     # owner = ".tmux";
    #     # repo = "gpakosz";
    #     # rev = "129d6e7ff3ae6add17f88d6737810bbdaa3a25cf";
    #     rev = "87dcd13a28aeb5f18baee630e24b3f5765ae3a4f";
    #     # sha256 = "1r65pp1gpyrjnkvv820rik34fn8247kpdi828bn35yrnw4dhi32f";
    #     # leaveDotGit = true;
    #   };
    # };
    # ".tmux.conf".source = ../.tmux.conf;
    # ".tmux.conf.local".source = ../.tmux.conf.local;
    # ".config/.tmux.conf.local".source = ~/dotfiles/.tmux.conf.local;
    # ".config/toxiproxy.json".source = ~/dotfiles/toxiproxy.json;
    # "Projects/AdQuick/.tmuxinator.yml".source = ~/dotfiles/.tmuxinator.adquick.yml;
    # "Projects/AdQuick/adquick/lefthook.yml".source = ~/dotfiles/lefthook/lefthook.yml;
    # "Projects/AdQuick/adquick/lefthook-local.yml".source = ~/dotfiles/lefthook/lefthook-local.yml;
    # "Projects/AdQuick/adquick/.aider.conf.yml".source = ~/dotfiles/aider/.aider.conf.yml;
    # ".config/tmuxinator/emamux.yml".source = ~/dotfiles/.tmuxinator.emamux.yml;
    # ".newsboat/config".source = ~/dotfiles/newsboat/config;

    ".rbenv" = {
      # source = pkgs.fetchFromGitHub {
        # owner = "rbenv";
        # repo = "rbenv";
        # rev = "v1.3.2";
        # sha256 = "0zqd3dprfpxv2d44rk4zvq8s3fsmx4v1xwgrmf7j1dpc0phakd9y";
        # leaveDotGit = true;
      # };
      source = builtins.fetchGit {
        url = "git@github.com:rbenv/rbenv.git";
        rev = "10e96bfc473c7459a447fbbda12164745a72fd37";
      };
      recursive = true;
    };

    # ".rbenv/plugins/ruby-build" = {
      # source = builtins.fetchGit {
        # url = "git@github.com:rbenv/ruby-build.git";
        # rev = "876cdf3b11f50f842489e160ce32f8ff17eb2723";
        # # https://github.com/rbenv/ruby-build/commit/876cdf3b11f50f842489e160ce32f8ff17eb2723
        # # sha256 = "0zqd3dprfpxv2d44rk4zvq8s3fsmx4v1xwgrmf7j1dpc0phakd9y";
        # # leaveDotGit = true;
      # };
      # # source = pkgs.fetchFromGitHub {
      # #   owner = "rbenv";
      # #   repo = "ruby-build";
      # #   rev = "20250130";
      # #   sha256 = "0zqd3dprfpxv2d44rk4zvq8s3fsmx4v1xwgrmf7j1dpc0phakd9y";
      # #   leaveDotGit = true;
      # # };
      # recursive = true;
    # };

    ".eless" = {
      source = builtins.fetchGit {
        url = "git@github.com:kaushalmodi/eless.git";
        rev = "ee570e8987a34323cb229aa1b8b60b030590c7cf";
      };
      recursive = true;
    };
    # ".bin/eless".source = ~/.eless/eless;

    # # Building this configuration will create a copy of 'dotfiles/screenrc' in
    # # the Nix store. Activating the configuration will then make '~/.screenrc' a
    # # symlink to the Nix store copy.
    # ".screenrc".source = dotfiles/screenrc;

    # # You can also set the file content immediately.
    # ".gradle/gradle.properties".text = ''
    #   org.gradle.console=verbose
    #   org.gradle.daemon.idletimeout=3600000
    # '';
  };

  home.activation.ensureEmacsDirs = lib.hm.dag.entryAfter ["writeBoundary"] ''
    if [ ! -d "$HOME/.emacs.d" ]; then
      ${pkgs.git}/bin/git clone https://github.com/plexus/chemacs2.git "$HOME/.emacs.d"
    fi

    if [ ! -d "$HOME/.emacs.spacemacs" ]; then
      ${pkgs.git}/bin/git clone https://github.com/syl20bnr/spacemacs.git "$HOME/.emacs.spacemacs"
    fi

    if [ ! -d "$HOME/.emacs-kick" ]; then
      ${pkgs.git}/bin/git clone https://github.com/LionyxML/emacs-kick.git "$HOME/.emacs-kick"
    fi

    if [ ! -d "$HOME/.emacs-meow-kick" ]; then
      ${pkgs.git}/bin/git clone https://github.com/dcluna/emacs-meow-kick.git "$HOME/.emacs-meow-kick"
    fi
  '';

  home.activation.installTpm = lib.hm.dag.entryAfter ["writeBoundary"] ''
    if [ ! -d "$HOME/.tmux/plugins/tpm" ]; then
      PATH="${pkgs.openssh}/bin:$PATH" ${pkgs.git}/bin/git clone git@github.com:tmux-plugins/tpm.git "$HOME/.tmux/plugins/tpm"
    fi
  '';

  home.sessionVariables = {
    # EDITOR = "emacs";
  };

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;
  # TODO: migrate from tpm to zplug
  programs.zoxide = {
    enable = true;
    enableZshIntegration = true;
  };
  programs.zsh = {
    enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    defaultKeymap = "viins";
    initContent = lib.strings.fileContents ../.zshrc;
    oh-my-zsh = {
      enable = true;
      plugins = [
        "git"
        "ruby"
        "rails"
        "rake"
        "rake-fast"
        "rbenv"
        "node"
        "npm"
        "yarn"
        "rust"
        "osx"
        "history-substring-search"
        "docker"
        "docker-compose"
        "pyenv"
        "history"
        "mise"
      ];
    };
    zplug = {
      enable = true;
      plugins = [
        { name = "Morantron/tmux-fingers"; } # Simple plugin installation
        { name = "tmux-plugins/tmux-logging"; } # Simple plugin installation
        { name = "robhurring/tmux-spotify"; } # Simple plugin installation
        { name = "schasse/tmux-jump"; } # Simple plugin installation
        { name = "dracula/tmux"; } # Simple plugin installation
        # { name = "romkatv/powerlevel10k"; tags = [ as:theme depth:1 ]; } # Installations with additional options. For the list of options, please refer to Zplug README.
      ];
    };
  };
 programs.atuin = {
    enable = true;
    enableZshIntegration = true;
 };

  programs.direnv = {
      enable = true;
      # enableBashIntegration = true; # see note on other shells below
      nix-direnv.enable = true;
  };

  # programs.bash.enable = true; # see note on other shells below
}
