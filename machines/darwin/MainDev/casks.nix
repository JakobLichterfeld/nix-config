[
  # Development
  { name = "visual-studio-code"; } # Code Editor
  # { name = "antigravity-ide"; } # Google AI Coding Agent IDE, installed via Home-Manager instead
  # { name = "codex"; } # OpenAI's coding agent, installed via Home-Manager instead
  # { name = "claude-code"; } # installed via Home-Manager instead
  { name = "grok-build-app"; } # formerly Cursor
  { name = "cursor-cli"; }
  { name = "copilot-for-xcode"; }
  { name = "ollama-app"; } # Ollama: Local LLM inference
  { name = "devtoys"; } # Swiss Army knife for developers, it’s a toolbox of over 30+ handy utilities bundled into a clean UI
  { name = "sourcetree"; } # Git GUI
  {
    name = "android-studio";
    greedy = true; # Homebrew cannot detect that the installed version is outdated; without greedy it never upgrades this cask
  }
  { name = "android-commandlinetools"; }
  { name = "android-platform-tools"; }
  # { name = "flutter"; } # we currently use Flutter Version Management (FVM) to manage the global flutter version
  { name = "iloader"; } # iOS Sideloading Companion
  { name = "impactor"; } # iOS Sideloading Companion
  { name = "idevice-pair"; } # Generate pair records for iOS devices
  { name = "balenaetcher"; } # Tool to flash OS images to SD cards & USB drives
  { name = "orbstack"; } # Fast, light, powerful way to run containers
  { name = "wireshark-app"; } # Network protocol analyzer

  # Hardware
  { name = "logitech-g-hub"; } # adjust Logitech Keyboard Lights

  # Books
  { name = "calibre"; }

  # Communication
  { name = "betterdiscord-installer"; }

  # Remote
  { name = "unified-remote"; } # Control PC with Phone

  # Entertainment Tools
  { name = "steam"; }

  # Writing
  { name = "obsidian"; } # Note taking

  # Encryption and security tools
  { name = "tor-browser"; }

  # Image
  { name = "digikam"; } # Photo management application

  # Other
  { name = "tradingview"; }

  # Remote desktop
  {
    name = "xquartz";
    greedy = true; # Homebrew cannot detect that the installed version is outdated; without greedy it never upgrades this cask
  }
]
