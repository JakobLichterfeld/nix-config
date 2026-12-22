{ runCommand, codegraph }:
# What Claude Code is told about codegraph, written by the installer of the same codegraph: the text
# names its tools and commands, and a copy in this repository would keep the old ones after an update.
runCommand "codegraph-instructions.md"
  {
    nativeBuildInputs = [ codegraph ];
    env.CODEGRAPH_TELEMETRY = "0";
  }
  ''
    export HOME="$TMPDIR"
    codegraph install --target claude --location local --yes
    cp .claude/CLAUDE.md "$out"
  ''
