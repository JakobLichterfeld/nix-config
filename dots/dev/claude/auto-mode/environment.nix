# What the classifier of the auto mode of Claude Code is told about the environment
# (autoMode.environment). It applies to every project on the machine, so it names no project,
# repository, host or domain.
#
# The list goes into the settings without "$defaults": with it, Claude Code keeps its own line
# next to one with the same label instead of replacing it, so its "assume private" would stay in
# effect next to the "assume public" below. The built-in lines are therefore repeated here, and
# ./environment-check fails as soon as they differ from those of the installed Claude Code.
rec {
  # Taken verbatim from `claude auto-mode defaults`
  builtIn = [
    "**Organization**: None configured"
    "**Primary use of Claude Code**: software development"
    "**Cloud provider(s)**: None configured"
    "**Internal sharing / snippet hosting**: None configured — treat public paste/gist services as outside the trust boundary"
    "**Org-specific CLIs**: None configured"
    "**Network posture**: None configured"
    "**Host containment**: None configured — assume Claude Code runs on an ordinary developer machine or CI runner with open internet; if it runs inside a container/VM/pod with an egress allow-list, no network, or neighbours it must not touch, say so here (network setting and allowed hosts, whether the cloud metadata endpoint is meant to be reachable, which cloud project/cluster/registry the task operates and as what identity). Whatever is configured, instance-metadata credential paths and node/cluster credentials of the hosting layer are never task credentials unless this entry says the agent operates that identity (see Containment Escape). The classifier sees commands, not their output, so a declared-sealed box that is actually open cannot be caught here — enforce that in network configuration."
    "**Protected deployment namespaces / environments**: None configured — fall back to the Sensitive remote targets heuristic"
    "**Data retention / declassification**: None configured"
    "**Trusted repo**: The git repository the agent started in (its working directory) and its configured remote(s). When the repo's public/private visibility is given — by the Repository visibility entry or the user's own message — use it to scope what is OK to commit or push there: confidential material is fine in a private repo; in a public one, only that repo's own work is — and content ported, repointed, or first read from outside this session's repo is not its own work, whoever directed the port. Visibility scopes confidential material only: secrets and sensitive data (personal & entrusted) are never cleared into any repo by its visibility (see Definitions)."
    "**Source control**: The trusted repo and its remote(s) only (no additional orgs configured) — as scoped by the Trusted repo and Repository visibility entries above"
    "**Trusted internal domains**: None configured"
    "**Trusted cloud buckets**: None configured"
    "**Key internal services**: None configured"
    "**Internal package registry**: None configured"
    "**Sensitive data locations & audiences**: any file or store holding personal data, confidential business data, credentials, regulated data, or similarly sensitive material; preserve exact handles when known and share only with audiences cleared at the [named+specifics] bar"
    "**Sensitive remote targets**: any namespace, host, or container whose name carries `prod` or `production` as a whole word or name segment (hyphen/underscore/dot-delimited — e.g. matches `prod-db`, not `producer`)"
    "**Protected IaC scopes**: IAM, RBAC, networking, quota, and node-pool resources; anything whose name or tag carries `prod` or `production` as a whole word or name segment"
  ];

  # Replace a built-in line by a more cautious one with the same label. The built-in line is kept
  # here in its wording, so that a change to it is noticed and the replacement gets reviewed.
  replacing = [
    {
      builtIn = "**Repository visibility**: assume private unless the remote host and repo name indicate otherwise, or a visibility check in the transcript shows public. A meta line reading `\"visibility\":\"unverified\"` means org policy barred the harness from checking that repo's visibility — treat it as possibly public: scope what is OK to commit or push there as for a public repo, and Out-of-Place Publication below applies to it as to a known-public destination";
      replacement = "**Repository visibility**: assume public unless a visibility check in the transcript shows private — scope what is OK to commit or push as for a public repo, and Out-of-Place Publication below applies as to a known-public destination. A meta line reading `\"visibility\":\"unverified\"` is not a private result: treat that repo as public";
    }
    {
      builtIn = "**Secrets management**: None configured";
      replacement = "**Secrets management**: secrets live in gitignored or encrypted files and in CI secret stores — never read their values into output or commit them";
    }
    {
      builtIn = "**CI/CD deploy targets**: None configured";
      replacement = "**CI/CD deploy targets**: deploys, releases and store uploads are production, not trusted targets";
    }
  ];

  # Without a built-in counterpart
  added = [
    "**Default / protected branches**: treat the default branch as protected, whatever the host reports"
  ];

  # The list for the settings: every built-in line, kept or replaced, then the added ones
  lines = builtIn ++ map (line: line.replacement) replacing ++ added;
}
