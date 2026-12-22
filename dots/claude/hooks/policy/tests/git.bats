#!/usr/bin/env bats
# git: the agent reads, it never changes the repository.

load ../../tests/helpers

@test "git: only the read-only subcommands pass" {
  denies 'git commit -m x'
  allows 'echo $(git rev-parse HEAD)'
  allows 'git diff HEAD~1 -- flake.nix'
  allows 'git log --oneline | head'
  allows 'git diff --stat'
}

@test "git: --output is denied, it writes a file" {
  denies 'git diff --output=flake.lock'
  denies 'git log -1 --output out.txt'
}

@test "nix: commit-lock-file is denied, it commits without a git token" {
  denies 'nix flake update --commit-lock-file'
  denies 'nix flake lock --option commit-lock-file true'
  allows 'nix flake update --no-commit-lock-file'
  allows 'nix flake update'
}

@test "git: each read-only subcommand passes" {
  allows 'git status'
  allows 'git log -3'
  allows 'git diff'
  allows 'git show HEAD'
  allows 'git blame flake.nix'
  allows 'git rev-parse HEAD'
  allows 'git ls-files'
  allows 'git grep -n foo'
}

@test "git: the flags in front of a read-only subcommand pass" {
  allows 'git -C repo status'
  allows 'git -C a -C b status'
  allows 'git -c color.ui=false diff'
  allows 'git --no-pager log'
  allows 'git --git-dir=/x/.git --work-tree=/x status'
  allows 'git -p log'
  allows 'git -P diff'
  allows '/usr/bin/git status'
}

@test "git: every other subcommand is denied" {
  denies 'git add .'
  denies 'git push'
  denies 'git stash'
  denies 'git reset --hard'
  denies 'git restore .'
  denies 'git clean -fd'
  denies 'git rebase main'
  denies 'git checkout -b x'
  denies 'git merge x'
  denies 'git tag v1'
  denies 'git branch -D x'
  denies 'git fetch'
  denies 'git pull'
  denies 'git config user.name x'
  denies 'git lfs push origin main'
  denies 'git unknownfuturesubcommand'
  denies 'git'
}

@test "git: a denied subcommand is denied in every form" {
  denies '/usr/bin/git push'
  denies '"git" push'
  denies 'git -C repo commit -m x'
  denies 'git --no-pager push'
  denies 'git status && git add .'
  denies 'echo $(git push)'
  denies 'env git push'
}

# The price of not parsing the command: rephrase instead
@test "git: the token as an argument of an allowed command is denied" {
  denies 'git grep git'
  denies 'git diff -- git'
}

@test "git: names that only contain the token pass" {
  allows 'cat .gitignore'
  allows 'ls .git'
  allows 'cat git.txt'
  allows 'legit status'
  allows 'gitk'
}

@test "git: --output is denied in both spellings, a longer option name passes" {
  denies 'git diff --output out.patch'
  denies 'git show --output=out.txt HEAD'
  allows 'git diff --output-indicator-new=+'
}

@test "nix: commit-lock-file is denied as an option of its own too" {
  denies 'nix flake lock --commit-lock-file'
  denies 'nix build --option commit-lock-file true'
}

# `git-lfs push` runs the same program as `git lfs push`, which the allowlist denies
@test "git-<name>: a program of that name is denied like the subcommand it stands for" {
  denies 'git-lfs push origin main'
  denies 'git-lfs pull'
  denies 'git-lfs ls-files'
  denies 'git-lfs'
  denies 'git-filter-repo --path dir'
  denies 'git-receive-pack repo.git'
  denies '/opt/homebrew/bin/git-lfs push'
  denies '"git-lfs" push'
  denies 'cd repo && git-lfs push'
  denies 'exec git-lfs push'
  denies 'ls | git-lfs pointer --stdin'
  denies 'echo $(git-lfs env)'
}

@test "git-<name>: a mention of such a program passes" {
  allows 'brew info git-lfs'
  allows 'which git-lfs'
  allows 'grep -n git-lfs .gitattributes'
  allows 'ls git-lfs/'
  allows 'cat docs/git-lfs.md'
}
