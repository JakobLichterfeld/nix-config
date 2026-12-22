#!/usr/bin/env bats
# Package managers: registry mutations, version bumps and deploy scripts.

load ../../tests/helpers

@test "unpublish and deprecate are denied" {
  denies 'npm unpublish some-pkg@1.0.0'
  denies 'npm deprecate some-pkg@1.0.0 "old"'
}

@test "a version bump is denied, it commits and tags" {
  denies 'npm version patch'
  denies 'npm -w pkg version --no-git-tag-version minor'
  denies 'yarn version --patch'
  denies 'bun pm version 1.2.3'
}

@test "version queries pass" {
  allows 'npm version'
  allows 'npm version --json'
  allows 'npm view react version'
  allows 'npm pkg get version | cat'
}

@test "scripts: build passes, deploy is denied" {
  allows 'npm run build'
  denies 'npm run deploy'
}

@test "publishing and deploying is denied for every package manager" {
  for manager in npm pnpm yarn bun; do
    denies "$manager publish"
    denies "$manager run deploy"
    denies "$manager run deploy:production"
    denies "$manager run publish:beta"
    denies "$manager unpublish pkg@1.0.0"
    denies "$manager deprecate pkg@1.0.0 old"
  done
  denies 'npx npm@latest publish'
  denies '"npm" publish'
  denies 'cd pkg && pnpm publish'
}

# It can be passed on to a script that is harmless without it
@test "--remote is denied next to a package manager" {
  denies 'npm run dev -- --remote'
  denies 'pnpm dev --remote'
}

@test "every kind of version bump is denied" {
  for bump in major minor patch premajor preminor prepatch prerelease from-git; do
    denies "npm version $bump"
  done
  denies 'npm version --major'
  denies 'yarn version --new-version 1.2.3'
  denies 'npm version 2.0.0'
  denies 'npm version v2.0.0'
  denies 'pnpm version minor'
  denies 'npm version --no-git-tag-version patch'
}

@test "other scripts and names that only look alike pass" {
  for manager in npm pnpm yarn bun; do
    allows "$manager install"
    allows "$manager test"
    allows "$manager run build"
  done
  allows 'npm ci'
  allows 'npm run deployment-docs'
  allows 'yarn --version'
  allows 'npm view react versions'
  allows 'cat package.json'
}

# The price of not parsing the command: rephrase instead
@test "a denied word next to a package manager is denied as a mere mention" {
  denies 'echo deploy && npm test'
  denies 'npm test -- --grep publish'
}
