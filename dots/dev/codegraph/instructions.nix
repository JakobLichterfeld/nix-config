{ runCommand, codegraph }:
# What a coding agent is told about codegraph, written by the installer of the same codegraph: the
# text names its tools and commands, and a copy in this repository would keep the old ones after an
# update. It differs between the agents, because opencode names the tools differently.
{
  # Name of the agent, as the installer calls it
  agent,
  # File that the installer writes the text to
  file,
}:
runCommand "codegraph-instructions-${agent}.md"
  {
    nativeBuildInputs = [ codegraph ];
    env.CODEGRAPH_TELEMETRY = "0";
  }
  ''
    export HOME="$TMPDIR"
    codegraph install --target ${agent} --location local --yes
    cp ${file} "$out"
  ''
