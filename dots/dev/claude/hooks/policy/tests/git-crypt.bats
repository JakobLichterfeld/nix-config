#!/usr/bin/env bats
# git-crypt: the executable itself, and the files that .gitattributes hands to it.

load ../../tests/helpers

# A repository whose .gitattributes hands some paths to git-crypt
setup_file() {
  REPO="$(realpath "$BATS_FILE_TMPDIR")/repo"
  export REPO
  mkdir -p "$REPO/sub" "$REPO/anchored" "$REPO/elsewhere" "$REPO/with space"
  git -C "$REPO" init --quiet
  printf '%s\n' \
    'secret.nix filter=git-crypt-pq diff=git-crypt-pq' \
    '**/sensitive.nix filter=git-crypt diff=git-crypt' \
    'anchored/here.nix filter=git-crypt diff=git-crypt' \
    'with[[:space:]]space/here.nix filter=git-crypt diff=git-crypt' >"$REPO/.gitattributes"
  touch "$REPO/plain.nix" "$REPO/secret.nix" "$REPO/sub/sensitive.nix" "$REPO/sub/other.nix" \
    "$REPO/anchored/here.nix" "$REPO/elsewhere/here.nix" \
    "$REPO/with space/here.nix" "$REPO/with space/secret.nix" "$REPO/with space/plain.nix"
  ln -s secret.nix "$REPO/link-to-secret.nix"
  ln -s plain.nix "$REPO/link-to-plain.nix"
}

@test "git-crypt: only plain status passes" {
  denies 'git-crypt lock'
  denies 'git-crypt unlock'
  denies 'git-crypt unlock ~/key'
  denies 'cd repo && git-crypt lock'
  denies 'sudo git-crypt lock'
  denies 'git-crypt status -f'
  denies 'git-crypt status --fix'
  denies 'git-crypt status -e -f'
  denies 'git-crypt init'
  denies 'git-crypt'
  denies 'git-crypt status && git-crypt lock'
  allows 'git-crypt status'
  allows 'git-crypt status -e'
  allows 'git-crypt status | head -20'
  allows 'git-crypt status | cut -f1'
  allows 'grep git-crypt .gitattributes'
  allows 'ls -a .git-crypt'
}

@test "git-crypt files: the file tools are denied" {
  cwd="$REPO" denies_tool Read "$REPO/secret.nix"
  cwd="$REPO" denies_tool Read 'secret.nix'
  cwd="$REPO" denies_tool Edit "$REPO/sub/sensitive.nix"
  cwd="$REPO" denies_tool Write "$REPO/new/dir/sensitive.nix"
  cwd="$REPO" denies_tool NotebookEdit "$REPO/sub/sensitive.nix"
  cwd="$REPO" denies_tool Grep "$REPO/secret.nix"
  denies_tool Read "$REPO/secret.nix"
  cwd="$REPO" allows_tool Read "$REPO/plain.nix"
  cwd="$REPO" allows_tool Read "$REPO/.gitattributes"
  cwd="$REPO" allows_tool Grep "$REPO"
  cwd="$REPO" allows_tool Grep "$REPO/sub"
  allows_tool Read '/nonexistent/dir/file.txt'
}

@test "git-crypt files: a shell command that names one is denied" {
  cwd="$REPO" denies 'cat secret.nix'
  cwd="$REPO" denies 'cat sub/sensitive.nix | head'
  cwd="$REPO" denies 'grep -n foo sub/sensitive.nix'
  cwd="$REPO" denies 'cat sub/*.nix'
  cwd="$REPO" denies "cat $REPO/secret.nix"
  cwd="$REPO" denies 'head -n1 "secret.nix"'
  cwd="$REPO" allows 'cat plain.nix'
  cwd="$REPO" allows 'cat sub/other.nix'
  cwd="$REPO" allows 'grep -rn foo --exclude=secret.nix .'
  cwd="$REPO" allows 'ls sub'
}

# Not being able to ask git is not the same as "not encrypted"
@test "git-crypt files: a file in a repository that git cannot read is denied" {
  broken="$(realpath "$BATS_TEST_TMPDIR")/broken"
  mkdir -p "$broken"
  : >"$broken/.git"
  touch "$broken/file.nix"
  cwd="$broken" denies_tool Read "$broken/file.nix"
  denies_tool Read "$broken/file.nix"
  cwd="$broken" denies 'cat file.nix'
}

@test "git-crypt files: one far back in a long command is denied" {
  words="$(printf 'word%s ' {1..150})"
  cwd="$REPO" denies "echo $words; cat secret.nix"
  cwd="$REPO" allows "echo $words; cat plain.nix"
}

# A word that long is no path, and must not keep the other words from being checked
@test "git-crypt files: one next to an oversized word is denied" {
  oversized="$(head -c 2000000 /dev/zero | tr '\0' a)"
  cwd="$REPO" denies "cat secret.nix $oversized"
  cwd="$REPO" allows "cat plain.nix $oversized"
}

@test "git-crypt: every other subcommand is denied behind each prefix that puts it in command position" {
  denies 'exec git-crypt lock'
  denies 'env git-crypt unlock'
  denies 'time git-crypt lock'
  denies 'ls | git-crypt lock'
  denies '(git-crypt lock)'
  denies '`git-crypt lock`'
  denies '"git-crypt" lock'
  denies '/opt/homebrew/bin/git-crypt lock'
  denies 'git-crypt export-key key'
  denies 'git-crypt add-gpg-user user'
  denies 'git-crypt status; git-crypt unlock'
}

@test "git-crypt: plain status passes in every form, and so does a mention" {
  allows '"git-crypt" status'
  allows '/opt/homebrew/bin/git-crypt status'
  allows 'git-crypt status; ls'
  allows 'cd repo && git-crypt status -e'
  allows 'brew info git-crypt'
  allows 'man git-crypt'
}

@test "git-crypt files: each file tool is denied one, and passes a plain file" {
  for tool in Read Edit Write NotebookEdit Grep; do
    cwd="$REPO" denies_tool "$tool" 'secret.nix'
    cwd="$REPO" denies_tool "$tool" "$REPO/sub/sensitive.nix"
    cwd="$REPO" allows_tool "$tool" 'plain.nix'
    cwd="$REPO" allows_tool "$tool" "$REPO/sub/other.nix"
  done
}

@test "git-crypt files: a pattern with a directory only holds there" {
  cwd="$REPO" denies_tool Read 'anchored/here.nix'
  cwd="$REPO" allows_tool Read 'elsewhere/here.nix'
  cwd="$REPO" denies 'cat anchored/here.nix'
  cwd="$REPO" allows 'cat elsewhere/here.nix'
  cwd="$REPO" denies_tool Read 'with space/here.nix'
}

@test "git-crypt files: a link to one is denied, whatever its name" {
  cwd="$REPO" denies_tool Read 'link-to-secret.nix'
  cwd="$REPO" denies 'cat link-to-secret.nix'
  cwd="$REPO" allows_tool Read 'link-to-plain.nix'
  cwd="$REPO" allows 'cat link-to-plain.nix'
}

@test "git-crypt files: a path that leads to one through .. is denied" {
  cwd="$REPO/sub" denies_tool Read '../secret.nix'
  cwd="$REPO/sub" denies 'cat ../secret.nix'
  cwd="$REPO" denies 'cat sub/../secret.nix'
  cwd="$REPO" denies 'cat ./secret.nix'
}

@test "git-crypt files: one in another repository than that of the session is denied" {
  cwd="$BATS_TEST_TMPDIR" denies "cat $REPO/secret.nix"
  cwd="$BATS_TEST_TMPDIR" allows "cat $REPO/plain.nix"
  cwd="$BATS_TEST_TMPDIR" denies_tool Edit "$REPO/secret.nix"
}

@test "git-crypt files: every way of naming one in a command is denied" {
  cwd="$REPO" denies 'cat<secret.nix'
  cwd="$REPO" denies 'cat < secret.nix'
  cwd="$REPO" denies 'echo x >secret.nix'
  cwd="$REPO" denies 'echo x >> secret.nix'
  cwd="$REPO" denies "cat 'secret.nix'"
  cwd="$REPO" denies 'ls; cat secret.nix'
  cwd="$REPO" denies 'ls && cat secret.nix'
  cwd="$REPO" denies 'echo $(cat secret.nix)'
  cwd="$REPO" denies 'echo `cat secret.nix`'
  cwd="$REPO" denies 'cat s*.nix'
  cwd="$REPO" denies 'cat secret.ni?'
  cwd="$REPO" denies 'cat [s]ecret.nix'
  cwd="$REPO" denies 'cp secret.nix /tmp/copy'
  cwd="$REPO" denies 'cat "with space/secret.nix"'
}

# Taken apart at its space, such a path would name two files that do not exist
@test "git-crypt files: a quoted path with a space in it is denied as a whole" {
  cwd="$REPO" denies 'cat "with space/here.nix"'
  cwd="$REPO" denies "cat 'with space/here.nix'"
  cwd="$REPO" denies 'ls; head -n1 "with space/here.nix" | wc -c'
  cwd="$REPO" denies "cat \"$REPO/with space/here.nix\""
  cwd="$REPO" allows 'cat "with space/plain.nix"'
  cwd="$REPO" allows 'echo "nothing here.nix names a file"'
}

# The price of not parsing the command: rephrase instead
@test "git-crypt files: the name of one as a mere mention is denied" {
  cwd="$REPO" denies 'echo secret.nix'
  cwd="$REPO" denies 'grep -rn secret.nix .'
}

@test "git-crypt files: a command that names none passes" {
  cwd="$REPO" allows 'ls -la'
  cwd="$REPO" allows 'cat plain.nix sub/other.nix'
  cwd="$REPO" allows 'cat *.md'
  cwd="$REPO" allows 'cat /etc/hosts'
  cwd="$REPO" allows 'echo secret'
  cwd="$REPO" allows 'cat "with space/plain.nix"'
}

@test "git-crypt files: one as the value of an option is denied" {
  cwd="$REPO" denies 'grep --file=secret.nix plain.nix'
  cwd="$REPO" denies 'grep --file=sub/sensitive.nix plain.nix'
  cwd="$REPO" denies "grep --file=$REPO/secret.nix plain.nix"
  cwd="$REPO" denies 'sort --output=secret.nix plain.nix'
  cwd="$REPO" denies 'tar --create --file=out.tar --files-from=secret.nix'
  cwd="$REPO" denies 'grep -rn foo --include=secret.nix .'
  cwd="$REPO" denies 'cat --show-all=s*.nix'
  cwd="$REPO" allows 'grep --file=plain.nix sub/other.nix'
  cwd="$REPO" allows 'grep --color=always foo plain.nix'
}

# Such an option names what is not to be read
@test "git-crypt files: one that an option excludes passes" {
  cwd="$REPO" allows 'grep -rn foo --exclude=secret.nix .'
  cwd="$REPO" allows 'grep -rn foo --exclude-dir=anchored --exclude=sensitive.nix .'
  cwd="$REPO" allows 'tar --create --file=out.tar --exclude=secret.nix .'
}

# The header of the policy names these limits. The sandbox and the deny rules of a project are
# what holds here, not the hook.
@test "git-crypt files: what the check of a command does not see" {
  cwd="$REPO" allows 'grep -rn foo .'
  cwd="$REPO" allows 'cd anchored && cat here.nix'
  cwd="$REPO" allows 'cat with\ space/here.nix'
  cwd="$REPO" allows 'grep -fsecret.nix plain.nix'
  cwd="$REPO" allows 'name=secret; cat "$name.nix"'
  cwd="$REPO" allows_tool Grep "$REPO"
  expect_decision allow "$(jq -n --arg cwd "$REPO" '{tool_name: "Grep", cwd: $cwd, tool_input: {pattern: "x"}}')"
}

@test "git-crypt files: when git fails while answering, the call is denied" {
  mkdir "$BATS_TEST_TMPDIR/stub"
  printf '#!%s\ncase " $* " in *" check-attr "*) exit 1 ;; esac\nexec %q "$@"\n' \
    "$BASH" "$(command -v git)" >"$BATS_TEST_TMPDIR/stub/git"
  chmod +x "$BATS_TEST_TMPDIR/stub/git"
  hook_path="$BATS_TEST_TMPDIR/stub:$PATH"
  cwd="$REPO" denies_tool Read 'plain.nix'
  cwd="$REPO" denies 'cat plain.nix'
  denies_tool Read "$REPO/plain.nix"
}
