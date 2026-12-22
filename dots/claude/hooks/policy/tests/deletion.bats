#!/usr/bin/env bats
# Deletion: nothing is removed for good.

load ../../tests/helpers

@test "rm in any position is denied, trash passes" {
  denies 'trash foo && rm -rf bar'
  allows 'trash foo'
  denies "find . -name '*.tmp' -delete"
  denies "find . -name '*.tmp' -exec rm {} +"
  denies 'ls | xargs rm'
  denies "bash -c 'rm -rf x'"
}

@test "nix: garbage collection and deletion of generations are denied" {
  denies 'nix-collect-garbage -d'
  denies 'sudo nix-collect-garbage --delete-older-than 7d'
  denies 'nix-collect-garbage'
  denies 'nix store gc'
  denies 'nix store delete /nix/store/abc-foo'
  denies 'nix --extra-experimental-features nix-command store gc'
  denies 'nix-store --gc'
  denies 'nix-store --delete /nix/store/abc-foo'
  denies 'nix profile wipe-history'
  denies 'nix-env --delete-generations old'
  denies 'sudo nix-env -p /nix/var/nix/profiles/system --delete-generations +3'
}

@test "nix: queries of the store and the profiles pass" {
  allows 'nix-store -q --references /nix/store/abc-foo'
  allows 'nix store ls /nix/store/abc-foo'
  allows 'nix store info'
  allows 'nix store optimise'
  allows 'nix-env --list-generations'
  allows 'nix profile history'
  allows 'nix path-info -S .#x'
}

@test "rm, rmdir and unlink are denied in every form" {
  denies 'rm file'
  denies 'rm -rf dir'
  denies 'rmdir dir'
  denies 'unlink file'
  denies '/bin/rm file'
  denies '"rm" file'
  denies "'rm' file"
  denies 'env rm file'
  denies 'exec rm file'
  denies 'ls; rm file'
  denies 'ls && rmdir dir'
  denies 'echo $(rm file)'
}

# The price of not parsing the command: rephrase instead
@test "rm as a mere mention is denied" {
  denies 'echo rm'
  denies 'grep "rm" file'
  denies "printf 'run: rm'"
}

@test "names that only contain rm pass" {
  allows 'cat rm.txt'
  allows 'ls my-rm'
  allows 'npm run format'
  allows 'echo perform'
  allows 'grep -n r[m] file'
  allows 'trash file'
}

@test "nix: a deleting option is denied wherever it stands" {
  denies 'nix-env --delete-generations 14d'
  denies 'nix-collect-garbage --delete-older-than 30d'
  denies '/run/current-system/sw/bin/nix-collect-garbage'
  denies 'nix-store --verify --gc'
  denies 'home-manager expire-generations now; nix profile wipe-history'
}
