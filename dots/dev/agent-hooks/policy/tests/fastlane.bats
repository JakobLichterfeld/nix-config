#!/usr/bin/env bats
# fastlane: the lanes that commit, tag, push or upload to the stores, and the run subcommand.

load ../../tests/helpers

@test "every releasing lane is denied" {
  denies 'fastlane release'
  denies 'fastlane ios release'
  denies 'fastlane release_notes'
  denies 'fastlane ios release_candidate'
  denies 'fastlane promote'
  denies 'fastlane android alpha'
  denies 'fastlane ios beta'
}

# It runs any fastlane action by name
@test "the run subcommand is denied" {
  denies 'fastlane run upload_to_testflight'
  denies 'fastlane run'
}

@test "a denied lane is denied in every form" {
  denies 'bundle exec fastlane release'
  denies '/usr/local/bin/fastlane beta'
  denies '"fastlane" beta'
  denies 'cd ios && fastlane beta'
  denies 'fastlane "beta"'
  denies 'fastlane beta; echo done'
}

@test "the other lanes pass" {
  allows 'fastlane test'
  allows 'fastlane scan'
  allows 'bundle exec fastlane screenshots'
  allows 'fastlane lanes'
  allows 'fastlane --version'
  allows 'fastlane run_tests'
  allows 'fastlane test --release-notes notes.md'
}

@test "names that only contain fastlane pass" {
  allows 'cat fastlane/Fastfile'
  allows 'grep -n beta fastlane/Fastfile'
  allows 'ls fastlane'
  allows 'echo beta'
}

# The price of not parsing the command: rephrase instead
@test "the name of a denied lane next to fastlane is denied as a mere mention" {
  denies 'fastlane test --filter beta'
  denies 'echo beta && fastlane test'
}
