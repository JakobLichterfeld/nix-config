#!/usr/bin/env bats
# Publishing a package outside the scripts of a package manager.

load ../../tests/helpers

@test "pub publish is denied, for dart and for flutter" {
  denies 'dart pub publish'
  denies 'flutter pub publish'
  denies 'dart pub publish --dry-run'
  denies 'cd pkg && dart pub publish'
  denies 'dart pub publish; echo done'
}

@test "gem push and cargo publish are denied" {
  denies 'gem push pkg-1.0.0.gem'
  denies 'cargo publish'
  denies 'cargo publish --dry-run'
  denies 'cd crate && cargo publish'
}

@test "the other subcommands of these tools pass" {
  allows 'dart pub get'
  allows 'flutter pub get'
  allows 'dart pub outdated'
  allows 'dart analyze'
  allows 'gem install bundler'
  allows 'gem list'
  allows 'cargo build'
  allows 'cargo test'
}
