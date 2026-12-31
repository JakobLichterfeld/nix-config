{
  lib,
  python3Packages,
  system-sendmail,
}:
let
  project = (lib.importTOML ./src/pyproject.toml).project;
in
python3Packages.buildPythonApplication {
  pname = project.name;
  inherit (project) version;
  pyproject = true;

  src = lib.sources.sourceFilesBySuffices ./src [
    ".toml"
    ".py"
    ".html"
    ".css"
    ".js"
    ".svg"
  ];

  build-system = [ python3Packages.setuptools ];
  dependencies = [
    python3Packages.flask
    python3Packages.google-auth
    python3Packages.prometheus-client
    python3Packages.requests
    python3Packages.waitress
  ];

  # Finds the sendmail of the system the program runs on
  makeWrapperArgs = [
    "--prefix"
    "PATH"
    ":"
    (lib.makeBinPath [ system-sendmail ])
  ];

  # A failing test fails the build, so a broken version is never activated.
  nativeCheckInputs = [ python3Packages.unittestCheckHook ];
  unittestFlags = [
    "--top-level-directory"
    "."
    "--start-directory"
    "tests"
  ];

  meta = {
    inherit (project) description;
    mainProgram = project.name;
  };
}
