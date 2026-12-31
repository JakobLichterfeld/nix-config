{ pkgs }:

with pkgs;
[
  # General packages for development and system management
  act # Run your GitHub Actions locally

  # Development tools
  docker
  docker-compose
  # john # disabled because of Avast quarantine
  shellcheck
  shfmt
  actionlint # Static checker for GitHub Actions workflow files
  zizmor # Static analysis for GitHub Actions security issues
  nixfmt # Nix code formatter
  html-tidy
  chromedriver
  openssl
  rubocop # Ruby static code analyzer and formatter
  devenv # Fast, Declarative, Reproducible, and Composable Developer Environments
  nil # Nix Language server: An incremental analysis assistant for writing in Nix
  koboldcpp # self-host LLMs; way to run various GGML and GGUF models.

  # Python packages
  python313
  python313Packages.virtualenv # globally install virtualenv
  python313Packages.pip # globally install pip
  python313Packages.pillow # Friendly PIL fork (Python Imaging Library)

  # Node.js development tools
  nodemon
  prettier
  nodejs
  yarn

  # infrastructure
  ansible
  ansible-lint

  # Network
  # Not the Homebrew cask: it always installs ChmodBPF, a root daemon that lets every program of the
  # user capture network traffic. Without it, capture with `sudo tcpdump -w` and open the file.
  wireshark # Network protocol analyzer

  # Writing
  texliveFull
  pandoc

  # Text and terminal utilities
  binwalk

  # Remote desktop
  # Without its server: that uses an API of macOS 15.4, which the default SDK of nixpkgs lacks
  (freerdp.override { buildServer = false; })
  scrcpy # Android screen mirroring

]
