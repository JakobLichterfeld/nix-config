{ ... }:
let
  secretsBasePath = ./../../../../secrets;
in
{
  age.secrets.githubRunnerPat = {
    file = secretsBasePath + /githubRunnerPat.age; # content is a fine-grained GitHub PAT (github_pat_…) for the repo/org of machinesSensitiveVars.MainDev.githubRunnerUrl with one permission: repo URL → repository permission "Administration: Read and write" on that repo, org URL → organization permission "Self-hosted runners: Read and write"
    # stays root-only (agenix default owner): jobs run as _github-runner and must never read it; ../github-runner.nix mints the runner's short-lived registration tokens from it as root
    # cd secrets && EDITOR=nano nix --experimental-features 'nix-command flakes' run github:ryantm/agenix -- -e githubRunnerPat.age
  };
}
