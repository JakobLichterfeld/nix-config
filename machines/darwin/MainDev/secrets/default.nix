{ config, lib, ... }:
let
  secretsBasePath = ./../../../../secrets;
in
{
  age.secrets.githubRunnerPat = {
    file = secretsBasePath + /githubRunnerPat.age; # content is a fine-grained GitHub PAT (github_pat_…) for the repo/org of machinesSensitiveVars.MainDev.githubRunnerUrl with one permission: repo URL → repository permission "Administration: Read and write" on that repo, org URL → organization permission "Self-hosted runners: Read and write"
    # stays root-only (agenix default owner): jobs run as _github-runner and must never read it; ../github-runner.nix mints the runner's short-lived registration tokens from it as root
    # cd secrets && EDITOR=nano agenix -e githubRunnerPat.age -i ~/.config/age/jakob_pq.age
  };

  age.secrets.syncthingGuiPasswordMainDev = lib.mkIf config.services.syncthing-node.enable {
    file = secretsBasePath + /syncthingGuiPasswordMainDev.age; # content: see services.syncthing-node.guiPasswordFile
    # cd secrets && EDITOR=nano agenix -e syncthingGuiPasswordMainDev.age -i ~/.config/age/jakob_pq.age
    owner = config.system.primaryUser; # the launch agent that sets the password runs as this user
  };
}
