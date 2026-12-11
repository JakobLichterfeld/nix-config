{
  lib,
  stdenv,
}:

stdenv.mkDerivation {
  pname = "spotlight-exclude";
  version = "1.0.0";

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Makefile
      ./src
      ./tests
    ];
  };

  makeFlags = [ "PREFIX=${placeholder "out"}" ];

  # Runs `make check`: unit tests that never touch the live Search Privacy list
  doCheck = true;

  meta = {
    description = "Manages the Spotlight Search Privacy list from the command line";
    longDescription = ''
      macOS only lets you exclude a directory from Spotlight by hand in System Settings, and
      `mdutil` only switches indexing for a whole volume. This calls the private CoreServices
      functions that System Settings uses, so the list can be managed declaratively.
    '';
    platforms = lib.platforms.darwin;
    mainProgram = "spotlight-exclude";
  };
}
