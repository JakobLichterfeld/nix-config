#!/usr/bin/env bats
# Remote execution, root and deploys: what runs elsewhere or changes the system.

load ../../tests/helpers

@test "ssh is denied" {
  denies 'ssh host uptime'
}

@test "gh: only the read-only subcommand pairs pass" {
  denies 'gh pr create'
  allows 'gh pr view 12'
}

@test "sudo: any occurrence of the token is denied" {
  denies 'sudo darwin-rebuild build --flake .#MainDev'
  denies 'sudo ls /var/root'
  denies 'echo x | sudo tee /etc/hosts'
  denies '/usr/bin/sudo -n true'
  denies 'env sudo true'
  denies 'grep -n sudo flake.nix'
  allows 'grep -n sudo-keep-alive-wrapper flake.nix'
  allows 'grep -n sud[o] flake.nix'
}

@test "darwin-rebuild: build, --list-generations and --help pass" {
  allows 'darwin-rebuild build --flake .'
  allows 'darwin-rebuild build --flake .#'
  allows '/run/current-system/sw/bin/darwin-rebuild build'
  allows 'darwin-rebuild --list-generations'
  allows 'darwin-rebuild --help'
  allows 'darwin-rebuild build --flake .#switch'
  allows 'nix build .#darwinConfigurations.MainDev.system'
}

@test "darwin-rebuild: every activating or unknown form is denied" {
  denies 'darwin-rebuild switch --flake .#'
  denies 'sudo darwin-rebuild switch --flake .#'
  denies '/run/current-system/sw/bin/darwin-rebuild switch'
  denies '"darwin-rebuild" switch --flake .'
  denies 'darwin-rebuild --flake .# switch'
  denies 'darwin-rebuild build --flake .# switch'
  denies 'darwin-rebuild activate'
  denies 'darwin-rebuild --rollback'
  denies 'darwin-rebuild build --rollback'
  denies 'darwin-rebuild --switch-generation 41'
  denies 'darwin-rebuild -G 41'
  denies 'darwin-rebuild check --flake .#'
  denies 'darwin-rebuild edit'
  denies 'darwin-rebuild'
  denies 'darwin-rebuild --flake .# build'
  denies 'cd ~/repo && darwin-rebuild switch --flake .#;echo done'
}

@test "nix run nix-darwin follows the rules of darwin-rebuild" {
  denies 'nix run nix-darwin -- switch --flake .'
  denies 'nix run nix-darwin/master#darwin-rebuild -- switch'
  denies 'nix run github:nix-darwin/nix-darwin -- switch --flake .#MainDev'
  denies 'sudo nix run nix-darwin -- activate'
  denies 'nix run nix-darwin -- --rollback'
  denies 'nix run nix-darwin -- check --flake .'
  denies 'nix run nix-darwin'
  denies 'nix run nix-darwin -- --flake . build'
  denies "nix --extra-experimental-features 'nix-command flakes' run nix-darwin -- switch --flake ."
  denies "nix run 'nix-darwin' -- switch"
  allows 'nix run nix-darwin -- build --flake .'
  allows 'nix run "github:nix-darwin/nix-darwin" -- build --flake .#MainDev'
  allows 'nix run nix-darwin -- --help'
  allows 'nix flake update nix-darwin'
  allows 'nix flake metadata nix-darwin'
}

@test "deploy-rs is denied" {
  denies 'deploy .#MainServer'
  denies 'deploy'
  denies 'deploy --dry-activate .#MainServer'
  denies 'cd ~/repo && deploy .'
  denies 'nix shell nixpkgs#deploy-rs -c deploy .#MainServer'
  denies 'nix develop --command deploy .#MainServer'
  denies 'sudo deploy .'
  denies './result/bin/deploy .#MainServer'
  denies '"deploy" .#MainServer'
  denies 'echo start; deploy .#MainServer'
  denies 'echo $(deploy .)'
  denies 'nix run github:serokell/deploy-rs -- .#MainServer'
  denies 'nix run nixpkgs#deploy-rs -- --dry-activate .#MainServer'
  denies 'nix run .#deploy-rs'
}

@test "deploy-rs: mentions, builds and other flake references pass" {
  allows 'grep -n deploy flake.nix'
  allows 'grep -rn "deploy-rs" flake.nix flake.lock'
  allows 'cat apps/deploy.sh'
  allows 'nix build nixpkgs#deploy-rs'
  allows 'nix flake update deploy-rs'
  allows 'echo deploy'
  allows 'ls deploy'
  allows 'nix run nixpkgs#hello'
}

@test "every tool that runs or copies remotely is denied" {
  denies 'ssh host'
  denies 'scp file host:'
  denies 'sftp host'
  denies 'mosh host'
  denies 'rsync -a dir/ host:dir/'
  denies 'nixos-rebuild switch --flake .#MainServer'
  denies 'nixos-rebuild build'
  denies '/usr/bin/ssh host'
  denies '"ssh" host'
  denies 'cd dir && rsync -a a b'
  denies 'ssh'
}

@test "names that only contain such a tool pass" {
  allows 'ssh-keygen -l -f key.pub'
  allows 'ssh-add -l'
  allows 'cat ~/.ssh/config'
  allows 'ls .ssh'
  allows 'grep -n nixos-rebuild- README.md'
}

@test "gh: every read-only pair of subcommands passes" {
  for object in pr issue label release run repo; do
    for action in view diff list checks status; do
      allows "gh $object $action"
    done
  done
}

# Claude Code runs only plain calls of gh outside its sandbox, and inside it gh cannot reach GitHub
@test "gh: passes next to nothing but cd and other calls of gh" {
  allows 'gh pr list 2>&1'
  allows 'cd repo && gh pr list'
  allows 'gh pr list && gh issue list'
  allows 'gh pr list || gh issue list'
  allows 'gh pr list; gh issue list'
  allows $'gh pr list\ngh issue list'
  allows $'# open pull requests\ngh pr list'
  allows $'gh pr list \\\n  --limit 1'
  allows "gh pr list --json number --jq '.[] | .number'"
  allows $'gh pr list --json number --jq \'.[]\n  | .number\''
}

@test "gh: denied with a pipe, a redirect, another program or anything in front of its name" {
  denies 'gh pr list | head'
  denies 'gh pr list > prs.json'
  denies 'gh pr list 2>/dev/null'
  denies 'gh pr list; echo done'
  denies 'echo start && gh pr list'
  denies 'GH_PAGER=cat gh pr list'
  denies '/opt/homebrew/bin/gh pr view 12 --json title'
  denies 'echo "$(gh pr list)"'
  denies 'for number in 1 2; do gh pr view $number; done'
}

@test "gh: a quoted mention passes next to other programs" {
  allows "grep -rn 'gh pr list' docs | head"
}

@test "gh label: listing passes, every change is denied" {
  allows 'gh label list'
  allows 'gh label list --repo o/r --limit 500 --json name,description'
  denies 'gh label create bug'
  denies 'gh label edit bug --name defect'
  denies 'gh label delete bug --yes'
  denies 'gh label clone o/r'
  denies 'gh label list && gh label delete bug --yes'
}

@test "gh api: a path below repos/ passes, with the flags that only shape the output" {
  allows 'gh api repos/o/r'
  allows 'gh api /repos/o/r/pulls/12/comments'
  allows 'gh api repos/{owner}/{repo}/pulls'
  allows "gh api 'repos/o/r/issues?state=open&per_page=100'"
  allows 'gh api "repos/o/r/issues?state=open&per_page=100"'
  allows 'gh api --paginate --slurp repos/o/r/issues'
  allows "gh api repos/o/r --jq '.name'"
  allows "gh api repos/o/r --jq='.name'"
  allows 'gh api repos/o/r --jq ".name"'
  allows 'gh api repos/o/r -q .name'
  allows "gh api --paginate 'repos/o/r/dependabot/alerts?state=open' --jq '.[] | [.number, (.fix.identifier // \"none\")] | @tsv'"
  allows 'gh api repos/o/r && gh api repos/o/r/issues'
}

@test "gh api: denied with a pipe or a path in front of its name, like every call of gh" {
  denies '/opt/homebrew/bin/gh api repos/o/r'
  denies 'gh api repos/o/r | head'
}

@test "gh api: a flag that sends data or sets the method, a header or the host is denied" {
  for flag in '-X DELETE' '-XDELETE' '--method PATCH' '--method=PATCH' \
    '-f a=b' '-fa=b' '--raw-field a=b' '-F a=b' '-Fa=b' '--field=a=b' \
    '--input file' '--input=file' '-H a:b' '--header a:b' '--hostname example.com'; do
    denies "gh api $flag repos/o/r"
    denies "gh api repos/o/r $flag"
    denies "gh api repos/o/r --jq '.name' $flag"
  done
}

@test "gh api: anything but one path below repos/ is denied" {
  denies 'gh api'
  denies 'gh api --paginate'
  denies 'gh api user'
  denies 'gh api graphql'
  denies 'gh api https://api.github.com/repos/o/r'
  denies "gh api 'https://example.com/repos/o/r'"
}

@test "gh api: what the shell expands or continues on the next line is denied" {
  denies 'gh api repos/o/r/$path'
  denies 'gh api "repos/o/r/$(gh pr merge 12)"'
  denies 'gh api "repos/o/r/`gh pr merge 12`"'
  denies 'gh api repos/o/r --jq "$(gh pr merge 12)"'
  denies "bash -c \"gh api repos/o/r --jq '\$(gh pr merge 12)' | head\""
  denies $'gh api repos/o/r \\\n  -X DELETE'
  denies $'gh api repos/o/r\\\n  -X DELETE'
}

@test "gh api: a read does not cover a write next to it" {
  denies 'gh api repos/o/r && gh pr merge 12'
  denies 'gh api repos/o/r;gh pr merge 12'
  denies 'gh api repos/o/r; gh api repos/o/r -X DELETE'
}

@test "gh: everything else is denied" {
  denies 'gh api graphql -f query=x'
  denies 'gh pr merge 12'
  denies 'gh pr comment 12 -b x'
  denies 'gh pr close 12'
  denies 'gh issue create'
  denies 'gh release create v1'
  denies 'gh repo delete o/r'
  denies 'gh run rerun 1'
  denies 'gh workflow run build.yml'
  denies 'gh auth token'
  denies 'gh secret set X'
  denies 'gh'
  denies '"gh" pr create'
  denies '/opt/homebrew/bin/gh pr create'
  denies 'gh pr view 12 && gh pr merge 12'
}

@test "gh: names that only contain the token pass" {
  allows 'echo high'
  allows 'cat gh.txt'
  allows 'ls .github'
}

@test "sudo: denied in every form" {
  denies 'sudo'
  denies '"sudo" ls'
  denies 'ls && sudo ls'
  denies 'echo $(sudo ls)'
  denies 'exec sudo ls'
}

@test "darwin-rebuild: a quoted or prefixed allowed form passes, a quoted bare name is denied" {
  allows '"darwin-rebuild" build'
  allows 'cd repo && darwin-rebuild build --flake .'
  denies '"darwin-rebuild"'
  denies 'darwin-rebuild build && darwin-rebuild switch'
}

@test "deploy-rs: denied behind each prefix that puts it in command position" {
  denies 'exec deploy .'
  denies 'env deploy .'
  denies 'time deploy .'
  denies 'nice deploy .'
  denies 'command deploy .'
  denies 'ls | deploy'
  denies 'ls & deploy .'
  denies '(deploy .)'
  denies '`deploy .`'
  denies 'nix develop -c deploy .'
}
