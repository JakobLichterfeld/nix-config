# shellcheck shell=bash
# Policy of the PreToolUse hook for Claude Code and Codex. This file is not run
# directly: the hook that Nix builds runs it with fixed tools, the names of
# the flake apps and a time limit. Its tests are in ./tests. Matcher: the
# shell tools Bash|Monitor|mcp__terminal__run_in_terminal and the file tools
# Read|Edit|Write|NotebookEdit|Grep, in Codex only Bash. Guards against
# ACCIDENTAL direct invocations.
# File tools: a path that .gitattributes hands to git-crypt is denied, and so
# is one in a repository for which git gives no answer.
# Shell commands: fail-closed on RECOGNIZED, unobfuscated tokens — five layers:
#   1) git ALLOWLIST: only read-only subcommands pass (status/log/diff/show/
#      blame/rev-parse/ls-files/grep, with optional path prefix and the flags
#      -C/-c/--no-pager/--git-dir=/--work-tree=/-p/-P). EVERY other occurrence
#      of a `git` token is denied — unknown and future subcommands included.
#      Also denied: `--output` next to a git token (diff/log/show would write
#      a file) and nix's commit-lock-file (commits without a git token).
#      A program named git-<name> (git-lfs, ...) is denied in command
#      position: it runs the subcommand `git <name>`, which is denied too.
#      git-crypt is such a program with a rule of its own: denied except
#      plain `git-crypt status` (lock/unlock rewrite the working tree).
#      A command that names a git-crypt file (`cat users/x/git.nix`) is
#      denied too, best effort: a recursive read of a directory is not seen.
#   2) rm/rmdir/unlink: ANY occurrence of the token (with optional path
#      prefix) is denied, regardless of position — this deliberately covers
#      wrappers (exec, sudo -u, env -i, nice -n, redirections, VAR="x y"
#      prefixes) by not trying to parse them at all.
#      Nix store and generation deletion is denied as well:
#      nix-collect-garbage, nix-store --gc/--delete, nix store gc/delete,
#      --delete-generations, --delete-older-than, wipe-history.
#   3) Shell indirection: eval and find -delete are denied (`nix eval` is
#      not the shell builtin and passes). xargs, find -exec/-execdir and
#      bash|sh|zsh|dash -c pass; the commands they run are still subject to
#      the token checks of every layer (`xargs rm`, `find -exec rm` and
#      `bash -c 'rm x'` stay denied). Quoted tokens ("eval", 'find') are
#      covered too — a quoted command name is still executable.
#      A pipe or process substitution into bash|sh|zsh|dash is denied
#      (`curl ... | bash`): that code never appears in the command line.
#      sudo: ANY occurrence of the token is denied — what follows runs as
#      root, outside every rule here.
#      Remote execution and deploys are the same category, one hop further:
#      ssh|scp|sftp|mosh|rsync|nixos-rebuild are denied wholesale — what
#      runs on the other end (or gets deployed/overwritten) cannot be
#      checked here.
#      darwin-rebuild has an ALLOWLIST: only build, --list-generations and
#      --help pass; switch/activate/--rollback/--switch-generation and every
#      other form are denied (they activate a system generation locally).
#      `nix run nix-darwin -- <action>` is the same tool and follows the
#      same rules.
#      deploy-rs is denied wholesale: `deploy` in command position and
#      `nix run` with a flake reference containing deploy-rs.
#      curl/wget requests that write (-X POST|PUT|PATCH|DELETE, -d/--data*,
#      --json, -F/--form, -T/--upload-file, wget --post-*/--body-*/--method)
#      are denied unless every URL targets loopback (localhost, 127.0.0.1,
#      [::1]).
#      gh has a read-only ALLOWLIST like git: the subcommand pairs
#      (pr|issue|label|release|run|repo) + (view|diff|list|checks|status) pass
#      (needed for /review), and so does gh api with one path below repos/
#      and no flags but --paginate, --slurp, --jq and -q (always a GET);
#      every remaining gh token is denied, including gh api graphql. This
#      also guards a future gh installation. An allowed call passes only
#      where it works, outside the sandbox of Claude Code: next to nothing
#      but cd and other calls of gh, without a pipe or redirect.
#   4) fastlane: the mutating lanes and the dynamic `run` subcommand are
#      denied — release, any release_* sub-lane, promote, android alpha,
#      ios beta, plus `run`, which executes arbitrary fastlane actions
#      dynamically, eval-like (`fastlane run upload_to_testflight`). These
#      commit, tag, push, upload to stores, or submit for review; only
#      Jakob runs them. Non-mutating lanes (test, scan, screenshots, ...)
#      pass.
#   5) Project production operations:
#      - package-manager deploy/publish/unpublish/deprecate scripts,
#        forwarded --remote, and `version <bump>` (commits and tags)
#      - Wrangler fail-closed except types/dev/version/help
#      - Cloudflare R2 uploader only in --remote mode
#      - Firebase Admin mutations; sendPromoEmails allows --dry-run;
#        unknown commands denied when firebase_admin_sdk is in play
#      - Firebase/FlutterFire fail-closed except emulators, *:list, *:get,
#        functions:log, version/help; package publication
#      - every app of the nix-config flake (they switch, deploy, or commit
#        and push): `nix run .#<app>` and the built executables. Nix passes
#        the names in, so a new or renamed app is covered automatically.
# Accepted false positives (fail-closed by design — rephrase instead):
#   - strings merely CONTAINING a token: `echo rm`, `printf 'run: git commit'`
#   - `git` as an ARGUMENT to allowed git commands: `git grep git`,
#     `git diff -- git` (the second `git` token is not in allowed form)
#   - fastlane + lane token only need to CO-OCCUR anywhere in the command:
#     `fastlane test --filter beta` and `echo beta && fastlane test` are
#     denied although the invoked lane is harmless
#   - production-tool and action tokens only need to CO-OCCUR; for example,
#     `echo deploy && npm test` may be denied. Rephrase token mentions.
#   - sendPromoEmails is allowed when --dry-run occurs in the same Bash tool
#     call; this is convenience logic, not a security boundary.
# NOT a security boundary against deliberate bypass (quoting tricks, variable
# expansion, dynamically built commands); a regex cannot analyze shell code in
# general. Purpose: Jakob commits every step himself; deletions go to the
# Trash via `trash`.

# jq is required both for parsing the hook input and for emitting decisions.
# If it is unavailable, emit a static deny decision instead of failing open.
if ! command -v jq >/dev/null 2>&1; then
  printf '%s\n' \
    '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked by hook: jq is unavailable, so the Bash command cannot be inspected safely."}}'
  exit 0
fi

deny() {
  jq -n --arg reason "$1" \
    '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$reason}}'
  exit 0
}

input="$(cat)"

# The names of the flake apps come from Nix. Without them, unset or empty, the
# rule for the apps would deny nothing, so the policy refuses to run outside
# the built hook.
if [ -z "${NIX_CONFIG_APPS:-}" ] || [ -z "${NIX_CONFIG_APP_PROGRAMS:-}" ]; then
  deny "Blocked by hook: the policy ran outside the hook that Nix builds, so the names of the flake apps are missing."
fi

# Monitor can watch a WebSocket instead of running a command: no shell
# command exists then, so there is nothing to inspect. Every other call
# without a command string stays denied below.
if printf '%s' "$input" | jq -e \
  '.tool_name == "Monitor" and .tool_input.command == null and .tool_input.ws != null' \
  >/dev/null 2>&1
then
  exit 0
fi

# Session working directory (empty when absent). Relative paths are resolved
# against it, and it recognizes the Firebase Admin CLI when the shell already
# sits inside its directory.
cwd_dir="$(printf '%s' "$input" | jq -r '.cwd | strings' 2>/dev/null)" ||
  deny "Blocked by hook: the session directory of the tool call could not be read, so its paths cannot be checked against git-crypt."

# --- git-crypt -------------------------------------------------------------
# Whether a directory (absolute) lies in a git repository: it or a directory
# above it holds a .git entry. Decided without git, so that "no repository"
# and "git could not answer" are told apart.
in_repository() {
  local dir="$1"
  while :; do
    [ -e "$dir/.git" ] && return 0
    [ "$dir" = "/" ] && return 1
    dir="${dir%/*}"
    dir="${dir:-/}"
  done
}

# Looks for a path that .gitattributes hands to git-crypt (filter=git-crypt*)
# among the given ones (absolute, one per line on stdin). git itself answers,
# so there is no second list to maintain. A path does not have to exist: a
# new file that would be encrypted counts too. $1 is the directory whose
# repository most paths belong to; they are asked in one call, every other
# path from its nearest existing directory.
#   0: prints the first such path
#   1: there is none; a path outside every repository is never one
#   2: prints a path in a repository for which git gave no answer
first_git_crypt_path() {
  local base="$1" top="" path dir inside="" answer hit
  if in_repository "$base"; then
    top="$(git -C "$base" rev-parse --show-toplevel 2>/dev/null)" || top=""
  fi
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    if [ -n "$top" ] && [ "${path#"$top"/}" != "$path" ]; then
      # Appended in place: inside="$inside$path" copies all paths every time
      inside+="$path"$'\n'
      continue
    fi
    dir="$path"
    while [ ! -d "$dir" ] && [ "$dir" != "/" ]; do
      dir="${dir%/*}"
      dir="${dir:-/}"
    done
    in_repository "$dir" || continue
    if ! answer="$(git -C "$dir" check-attr filter -- "$path" 2>/dev/null)"; then
      printf '%s\n' "$path"
      return 2
    fi
    case "$answer" in
      *": filter: git-crypt"*)
        printf '%s\n' "$path"
        return 0
        ;;
    esac
  done
  if [ -n "$inside" ]; then
    if ! answer="$(printf '%s' "$inside" |
      git -C "$top" check-attr --stdin filter 2>/dev/null)"; then
      printf '%s\n' "$top"
      return 2
    fi
    # Searched without grep: one that gets killed here looks like no match
    while IFS= read -r hit; do
      case "$hit" in
        *": filter: git-crypt"*)
          printf '%s\n' "${hit%%: filter: *}"
          return 0
          ;;
      esac
    done <<<"$answer"
  fi
  return 1
}

# Denies when one of the given paths (absolute, one per line on stdin) is a
# git-crypt file, or when that could not be found out.
deny_git_crypt_paths() {
  local found status=0
  found="$(first_git_crypt_path "$1")" || status=$?
  case "$status" in
    0) deny "Blocked by hook: $found is encrypted with git-crypt (.gitattributes). The agent neither reads nor writes such a file — ask Jakob for what you need from it." ;;
    1) ;;
    *) deny "Blocked by hook: git gave no answer on whether $found is encrypted with git-crypt, so the call is denied instead of passing unchecked." ;;
  esac
}

# File tools carry one path. Nothing else is checked for them.
tool_name="$(printf '%s' "$input" | jq -r '.tool_name | strings' 2>/dev/null)" ||
  tool_name=""

case "$tool_name" in
  Read | Edit | Write | NotebookEdit | Grep)
    tool_path="$(printf '%s' "$input" | jq -r \
      '.tool_input | objects | (.file_path // .notebook_path // .path // empty) | strings' 2>/dev/null)" ||
      deny "Blocked by hook: the path of the tool call could not be read, so it cannot be checked against git-crypt."
    if [ -n "$tool_path" ]; then
      case "$tool_path" in
        /*) ;;
        *) tool_path="${cwd_dir:-$PWD}/$tool_path" ;;
      esac
      resolved="$(realpath -m -- "$tool_path" 2>/dev/null)" ||
        deny "Blocked by hook: the path of the tool call could not be resolved, so it cannot be checked against git-crypt."
      deny_git_crypt_paths "${cwd_dir:-/}" <<<"$resolved"
    fi
    exit 0
    ;;
esac

if ! cmd="$(printf '%s' "$input" | jq -er \
  '.tool_input.command | select(type == "string")' 2>/dev/null)"
then
  deny "Blocked by hook: malformed or missing Bash command input."
fi

[ -z "$cmd" ] &&
  deny "Blocked by hook: empty Bash command input cannot be inspected safely."

# Prefix that puts the token after it in command position: start of a
# command, after ; & | ( or a backtick, or after sudo/exec/env/time/nice/
# command/--/-c/--command, with an optional quote and path prefix. Used
# where a token is also a common search word (deploy, git-crypt), so that
# `grep deploy flake.nix` stays allowed.
cmd_pos_pat="(^|[;&|(\`]|(^|[[:space:]])(sudo|exec|env|time|nice|command|--|-c|--command)[[:space:]])[[:space:]]*([\"']?)([^[:space:]]*/)?"

# --- Layer 1: git allowlist ------------------------------------------------
# Strip every ALLOWED read-only git invocation, then deny if any `git` token
# remains anywhere in the command (fail-closed for all other subcommands).
# If sed ever fails, fall back to the unstripped command so the check stays
# fail-closed instead of matching against "" (same hardening as gh/Wrangler).
if ! stripped="$(
  printf '%s\n' "$cmd" |
    sed -E 's@(^|[^[:alnum:]_.-])([^[:space:]]*/)?git([[:space:]]+(-C[[:space:]]+[^[:space:]]+|-c[[:space:]]+[^[:space:]]+|--no-pager|--git-dir=[^[:space:]]+|--work-tree=[^[:space:]]+|-p|-P))*[[:space:]]+(status|log|diff|show|blame|rev-parse|ls-files|grep)([[:space:]]|$|[;&|)])@\1__GITOK__\6@g'
)"
then
  stripped="$cmd"
fi
if printf '%s\n' "$stripped" | grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?git([[:space:]]|\$|[;&|)\"'])"; then
  deny "Blocked by hook: only read-only git is allowed (status/log/diff/show/blame/rev-parse/ls-files/grep). Jakob commits every step himself — propose a commit message instead."
fi

# `--output[=<file>]` turns the otherwise read-only diff/log/show into a
# file write that overwrites existing content. Denied next to any git token.
if printf '%s\n' "$cmd" | grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?git([[:space:]]|\$|[;&|)\"'])" &&
  printf '%s\n' "$cmd" | grep -Eq "(^|[[:space:]\"'])--output([[:space:]=\"']|\$|[;&|)])"
then
  deny "Blocked by hook: git --output writes a file and can overwrite existing content. Print to stdout instead."
fi

# nix commits on its own with `nix flake update|lock --commit-lock-file` or
# `--option commit-lock-file true` — a git commit without a git token.
# `--no-commit-lock-file` is the safe negation and stays allowed.
if printf '%s\n' "$cmd" | grep -Eq "(^|[[:space:]\"'])(--)?commit-lock-file([[:space:]=\"']|\$|[;&|)])"; then
  deny "Blocked by hook: commit-lock-file makes nix create a git commit. Run the command without it — Jakob commits the lockfile himself."
fi

# A program named git-<name> (git-lfs, git-filter-repo, ...) is an executable
# of its own, so the git allowlist never sees it, although `git <name>` runs
# the same program and is denied there. Denied in command position, so that
# both spellings are treated alike; a mention such as `brew info git-lfs`
# passes. git-crypt is left out here, it has its own rule below. If sed ever
# fails, it is not left out and denied as well.
if ! git_programs="$(printf '%s\n' "$cmd" | sed -E 's#git-crypt#__GITCRYPT__#g')"; then
  git_programs="$cmd"
fi
if printf '%s\n' "$git_programs" |
  grep -Eq "${cmd_pos_pat}git-[[:alnum:]][[:alnum:]_.-]*([\"']?)([[:space:]]|\$|[;&|)\`])"
then
  deny "Blocked by hook: a git-<name> program runs a git subcommand that the allowlist of read-only subcommands does not cover. Jakob runs it himself; propose the exact command instead."
fi

# git-crypt is its own executable, so the git allowlist never sees it.
# lock/unlock rewrite the working tree and `status -f` re-stages files; only
# plain `git-crypt status` passes (it lists file names, never content).
git_crypt_pat="${cmd_pos_pat}git-crypt([\"']?)([[:space:]]|\$|[;&|)\`])"
git_crypt_reason="Blocked by hook: only plain \`git-crypt status\` is allowed. lock/unlock/init and status -f rewrite the working tree or the index — Jakob runs them himself."

if printf '%s\n' "$cmd" | grep -Eq "$git_crypt_pat"; then
  if printf '%s\n' "$cmd" |
    grep -Eq "git-crypt[\"']?[[:space:]]+[\"']?status[\"']?([[:space:]]+[^[:space:]|;&]+)*[[:space:]]+(-[[:alnum:]]*f[[:alnum:]]*|--fix)([[:space:]]|\$|[;&|)])"
  then
    deny "$git_crypt_reason"
  fi

  if ! git_crypt_stripped="$(
    printf '%s\n' "$cmd" |
      sed -E "s#${cmd_pos_pat}git-crypt[\"']?[[:space:]]+[\"']?status[\"']?([[:space:]]|\$|[;&|)\`])#\1__GITCRYPTOK__\6#g"
  )"; then
    git_crypt_stripped="$cmd"
  fi

  if printf '%s\n' "$git_crypt_stripped" | grep -Eq "$git_crypt_pat"; then
    deny "$git_crypt_reason"
  fi
fi

# A command that names a git-crypt file is denied like a file tool, best
# effort: every word that is not an option is taken as a path relative to the
# session cwd, globs expanded there, and so is every quoted part as a whole,
# which holds a path with a space in it together, and the value of an option
# (`--file=<path>`), unless the option excludes (`--exclude=<path>`). A search
# word that happens to be such a file name is denied too (rephrase it). What
# cannot be seen: a recursive read of a directory (`grep -r x .`), paths
# behind a `cd` in the command, a space that is escaped with a backslash
# instead of quoted, and a value joined to a short option (`-f<path>`).
# Every word is looked at, however long the command is: the time limit of the
# hook is the only bound, and running into it blocks the call.
if [ -n "$cwd_dir" ] && [ -d "$cwd_dir" ]; then
  cd "$cwd_dir" 2>/dev/null ||
    deny "Blocked by hook: the session directory cannot be entered, so the paths in the command cannot be checked against git-crypt."
  split_reason="Blocked by hook: the command could not be split into its words, so the paths in it cannot be checked against git-crypt."
  words="$(printf '%s\n' "$cmd" | tr -s "[:space:];&|()<>\"'\`" '\n')" ||
    deny "$split_reason"
  # Exit code 1 of grep: the command has no quoted part
  quoted="$(printf '%s\n' "$cmd" | grep -oE "\"[^\"]*\"|'[^']*'")" ||
    [ "$?" -eq 1 ] || deny "$split_reason"
  quoted="$(printf '%s\n' "$quoted" | tr -d "\"'")" || deny "$split_reason"
  mapfile -t path_words < <(
    printf '%s\n' "$words" "$quoted" |
      while IFS= read -r word; do
        # Longer than a path can be (PATH_MAX): such a word names no file
        [ "${#word}" -le 4096 ] || continue
        case "$word" in
          # An option that excludes a file names what is not to be read
          --exclude*) continue ;;
          # The value of any other option can be a path
          -*=*) word="${word#*=}" ;;
          -*) continue ;;
        esac
        case "$word" in
          "") ;;
          *[*?[]*) compgen -G "$word" || true ;;
          *) printf '%s\n' "$word" ;;
        esac
      done
  )
  # In batches of 100 paths of at most 4096 bytes, which stays below the size
  # the system allows for the arguments of a command: above it realpath would
  # not start, and no path of the batch would be checked.
  resolved=""
  for ((i = 0; i < ${#path_words[@]}; i += 100)); do
    batch="$(realpath -m -- "${path_words[@]:i:100}" 2>/dev/null)" ||
      deny "Blocked by hook: the paths in the command could not be resolved, so they cannot be checked against git-crypt."
    resolved+="$batch"$'\n'
  done
  deny_git_crypt_paths "$cwd_dir" <<<"$resolved"
fi

# --- Layer 2: rm/rmdir/unlink — any token occurrence -----------------------
# Quotes count as terminators too: a quoted \"rm\" is still executable in
# shell, so `\"rm\" file` must not slip through (cost: quoted mentions like
# `grep \"rm\"` are blocked as well — search with r[m] instead).
if printf '%s\n' "$cmd" | grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?(rm|rmdir|unlink)([[:space:]]|\$|[;&|)\"'])"; then
  deny "Blocked by hook: rm/rmdir/unlink are not allowed — use \`trash <path>\` instead (moves to the Trash, recoverable)."
fi

# Nix store and generation deletion is irreversible too and never goes
# through the Trash; -d, --delete-generations and wipe-history also remove
# the generations a rollback needs. Denied: nix-collect-garbage in any form,
# nix-store --gc/--delete, nix store gc/delete, and the tokens
# --delete-generations, --delete-older-than, wipe-history anywhere.
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?nix-collect-garbage([\"']?)([[:space:]]|\$|[;&|)])" ||
  printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?nix-store([\"']?)[[:space:]]+(.*[[:space:]])?(--gc|--delete)([\"']?)([[:space:]]|\$|[;&|)])" ||
  printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?nix([\"']?)[[:space:]]+(.*[[:space:]])?store[[:space:]]+(gc|delete)([\"']?)([[:space:]]|\$|[;&|)])" ||
  printf '%s\n' "$cmd" |
  grep -Eq "(^|[[:space:]\"'])(--delete-generations|--delete-older-than|wipe-history)([\"']?)([[:space:]=]|\$|[;&|)])"
then
  deny "Blocked by hook: Nix garbage collection and generation deletion are irreversible and remove rollback targets. Jakob runs them himself; propose the exact command instead."
fi

# --- Layer 3: shell indirection, remote execution, deploys -----------------
# sudo crosses the privilege boundary: what follows runs as root and can
# change the system outside every rule here. ANY occurrence of the token is
# denied (same reasoning as rm): wrappers and prefixes are not parsed, and a
# mention such as `grep sudo file` is denied too (search with sud[o]).
if printf '%s\n' "$cmd" | grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?sudo([[:space:]]|\$|[;&|)\"'])"; then
  deny "Blocked by hook: sudo is not allowed — what needs root is Jakob's to run. Propose the exact command instead."
fi

# `nix eval` evaluates a Nix expression and prints the result; it is not the
# shell builtin. Strip it before the eval check. If sed ever fails, fall
# back to the unstripped command so the check stays fail-closed.
if ! eval_checked="$(
  printf '%s\n' "$cmd" |
    sed -E "s#(^|[^[:alnum:]_.-])nix[[:space:]]+eval([[:space:]]|\$|[;&|)])#\1__NIXOK__\2#g"
)"; then
  eval_checked="$cmd"
fi
if printf '%s\n' "$eval_checked" |
  grep -Eq "(^|[^[:alnum:]_.-])(eval)([\"']?)([[:space:]]|\$|[;&|)])"
then
  deny "Blocked by hook: eval is not allowed (cannot be checked statically). Run the command directly."
fi
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])find([\"']?)[[:space:]].*(-delete)([\"']?)([[:space:]]|\$|[;&|)])"
then
  deny "Blocked by hook: find -delete is not allowed. List first, then delete with \`trash\`."
fi

# A pipe or process substitution into a shell runs code that never appears
# in the command line (`curl ... | bash`, `bash <(curl ...)`), so no layer
# can check it. `cmd || bash script.sh` is not a pipe and stays allowed.
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^|])\\|&?[[:space:]]*(sudo([[:space:]]+-[^[:space:]]+)*[[:space:]]+)?([\"']?)([^[:space:]]*/)?(bash|sh|zsh|dash)([\"']?)([[:space:]]|\$|[;&|)])" ||
  printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?(bash|sh|zsh|dash)([\"']?)([[:space:]]+[^[:space:];&|]+)*[[:space:]]+<\\("
then
  deny "Blocked by hook: piping or substituting into a shell runs code that is not visible in the command line. Save it to a file and inspect it first."
fi
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?(ssh|scp|sftp|mosh|rsync|nixos-rebuild)([\"']?)([[:space:]]|\$|[;&|)])"
then
  deny "Blocked by hook: ssh/scp/sftp/mosh/rsync/nixos-rebuild are not allowed — remote commands and deploys cannot be checked statically. Jakob runs them himself; propose the exact command instead."
fi

# darwin-rebuild ALLOWLIST (mirrors gh): only forms that cannot activate a
# system generation pass — build, --list-generations, --help, with the
# subcommand directly after the command name. Every remaining darwin-rebuild
# token is denied: switch, activate, check, edit, unknown subcommands, and
# flags before the subcommand.
darwin_rebuild_pat="(^|[^[:alnum:]_.-])([^[:space:]]*/)?darwin-rebuild([\"']?)([[:space:]]|\$|[;&|)\"'])"

darwin_activating_pat="(^|[[:space:]\"'])(switch|activate|--rollback|--switch-generation|-G)([\"']?)([[:space:]=]|\$|[;&|)])"
darwin_activating_reason="Blocked by hook: darwin-rebuild switch/activate/--rollback/--switch-generation change the running system. Jakob runs them himself; propose the exact command instead. \`darwin-rebuild build\` is allowed."
darwin_allowlist_reason="Blocked by hook: only non-activating darwin-rebuild is allowed (build, --list-generations, --help, placed directly after the command name or after \`nix run nix-darwin --\`). Everything else is human-only — propose the exact command instead."

if printf '%s\n' "$cmd" | grep -Eq "$darwin_rebuild_pat"; then
  # darwin-rebuild reads its arguments in a loop, so an action token later in
  # the list replaces an allowed one (`darwin-rebuild build --flake .# switch`).
  # The activating tokens are therefore denied when they merely CO-OCCUR.
  if printf '%s\n' "$cmd" | grep -Eq "$darwin_activating_pat"; then
    deny "$darwin_activating_reason"
  fi

  if ! darwin_rebuild_stripped="$(
    printf '%s\n' "$cmd" |
      sed -E \
        "s#(^|[^[:alnum:]_.-])([^[:space:]]*/)?darwin-rebuild[\"']?[[:space:]]+[\"']?(build|--list-generations|--help)[\"']?([[:space:]]|\$|[;&|)])#\1__DARWINREBUILDOK__\4#g"
  )"; then
    darwin_rebuild_stripped="$cmd"
  fi

  if printf '%s\n' "$darwin_rebuild_stripped" | grep -Eq "$darwin_rebuild_pat"; then
    deny "$darwin_allowlist_reason"
  fi
fi

# `nix run` detection, shared by the checks below and by the nix-config flake
# apps in layer 5: a nix token plus a `run` token anywhere in the command.
nix_run=0
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?nix([\"']?)([[:space:]]|\$|[;&|)])" &&
  printf '%s\n' "$cmd" |
  grep -Eq "(^|[[:space:]\"'])run([\"']?)([[:space:]]|\$|[;&|)])"
then
  nix_run=1
fi

# darwin-rebuild without its command name: `nix run nix-darwin -- switch`,
# with any flake reference that contains nix-darwin (nix-darwin/master,
# github:nix-darwin/nix-darwin, ...). Same rules as above: activating tokens
# are denied when they co-occur, and only `-- build`, `-- --list-generations`
# and `-- --help` directly after the reference pass.
nix_darwin_ref_pat="(^|[[:space:]\"'])[^[:space:]\"']*nix-darwin"

if [ "$nix_run" = 1 ] &&
  printf '%s\n' "$cmd" | grep -Eq "$nix_darwin_ref_pat"
then
  if printf '%s\n' "$cmd" | grep -Eq "$darwin_activating_pat"; then
    deny "$darwin_activating_reason"
  fi

  if ! nix_darwin_stripped="$(
    printf '%s\n' "$cmd" |
      sed -E \
        "s#(^|[[:space:]\"'])[^[:space:]\"']*nix-darwin[^[:space:]\"']*[\"']?[[:space:]]+--[[:space:]]+[\"']?(build|--list-generations|--help)[\"']?([[:space:]]|\$|[;&|)])#\1__NIXDARWINOK__\3#g"
  )"; then
    nix_darwin_stripped="$cmd"
  fi

  if printf '%s\n' "$nix_darwin_stripped" | grep -Eq "$nix_darwin_ref_pat"; then
    deny "$darwin_allowlist_reason"
  fi
fi

# deploy-rs pushes a configuration to a remote machine. Denied wholesale:
# the `deploy` executable in command position (start of a command, after
# ; & | ( or a backtick, or after sudo/exec/env/time/nice/command/--/-c/
# --command) and `nix run` with a flake reference containing deploy-rs.
# A mention such as `grep deploy flake.nix` is not in command position and
# stays allowed.
deploy_rs_reason="Blocked by hook: deploy-rs deploys a configuration to a remote machine. Jakob runs it himself; propose the exact command instead."

if printf '%s\n' "$cmd" |
  grep -Eq "${cmd_pos_pat}deploy([\"']?)([[:space:]]|\$|[;&|)\`])"
then
  deny "$deploy_rs_reason"
fi

if [ "$nix_run" = 1 ] &&
  printf '%s\n' "$cmd" | grep -Eq "(^|[[:space:]\"'])[^[:space:]\"']*deploy-rs"
then
  deny "$deploy_rs_reason"
fi

# curl/wget requests that write reach any remote API past the CLI allowlists
# above (Cloudflare, Firebase, GitHub). A request counts as writing when,
# inside the curl/wget command itself (up to the next unquoted ; & |), it
# carries a body or upload flag or a writing method. Flags of later commands
# in a pipeline (`| tr -d`, `| cut -d:`) are outside that segment.
http_seg="([^|;&\"']|\"[^\"]*\"|'[^']*')*"
http_method="[\"']?(POST|PUT|PATCH|DELETE|post|put|patch|delete)"

if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?curl([\"']?)${http_seg}[[:space:]](-[[:alnum:]]*[dFT]|(--data(-raw|-binary|-urlencode|-ascii)?|--json|--form(-string)?|--upload-file)([[:space:]=]|\$)|(-[[:alnum:]]*X|--request)[[:space:]=]*${http_method})" ||
  printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?wget([\"']?)${http_seg}[[:space:]](--post-data|--post-file|--body-data|--body-file|--method[[:space:]=]+${http_method})"
then
  # Loopback targets are a local dev server and stay allowed, but only when
  # no other URL is left in the command once the loopback ones are removed.
  # If sed ever fails, nothing counts as loopback and the request is denied.
  if ! http_rest="$(
    printf '%s\n' "$cmd" |
      sed -E "s#(^|[^[:alnum:].-])(https?://)?(localhost|127\\.0\\.0\\.1|\\[::1\\])(:[0-9]+)?([/?[:space:]\"']|\$)#\1__LOOPBACK__\5#g"
  )"; then
    http_rest="$cmd"
  fi

  http_loopback=0
  case "$http_rest" in *__LOOPBACK__*) http_loopback=1 ;; esac

  if [ "$http_loopback" = 0 ] ||
    printf '%s\n' "$http_rest" | grep -Eq "[[:alpha:]][[:alnum:]+.-]*://"
  then
    deny "Blocked by hook: this curl/wget request writes to a remote host (body, upload, or POST/PUT/PATCH/DELETE). Jakob runs it himself; propose the exact command instead. Requests to localhost are allowed."
  fi
fi

# gh ALLOWLIST (mirrors the git layer): only read-only subcommand pairs and
# reads with gh api pass; every remaining gh token is denied.
# gh api sends a GET unless a flag sets the method or adds data. So it passes
# only when nothing but one path below repos/ and flags that shape the output
# stand before the end of the command. GraphQL is no such path: its query
# decides whether it writes. Values with $ or a backtick do not pass, because
# the shell may run a command inside them.
gh_api_path="(/?repos/[[:alnum:]_./{}-]+|'/?repos/[^'\$\`]+'|\"/?repos/[^\"\$\`\\\\]+\")"
gh_api_filter="([[:alnum:]_.]+|'[^'\$\`]+'|\"[^\"\$\`\\\\]+\")"
gh_api_flags="([[:space:]]+(--paginate|--slurp|(--jq[[:space:]=]|-q[[:space:]])[[:space:]]*${gh_api_filter}))*"

if ! gh_stripped="$(
  printf '%s\n' "$cmd" |
    sed -E \
      -e "s#(^|[^[:alnum:]_.-])([^[:space:]]*/)?gh[[:space:]]+api${gh_api_flags}[[:space:]]+${gh_api_path}${gh_api_flags}[[:space:]]*(\$|[;&|)])#\1__GHOK__ #g" \
      -e "s#(^|[^[:alnum:]_.-])([^[:space:]]*/)?gh[\"']?[[:space:]]+[\"']?(pr|issue|label|release|run|repo)[\"']?[[:space:]]+[\"']?(view|diff|list|checks|status)[\"']?([[:space:]]|\$|[;&|)])#\1__GHOK__\5#g"
)"
then
  gh_stripped="$cmd"
fi

if printf '%s\n' "$gh_stripped" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?gh([\"']?)([[:space:]]|\$|[;&|)\"'])"
then
  deny "Blocked by hook: only read-only gh is allowed (pr/issue/label/release/run/repo + view/diff/list/checks/status, and gh api with one path below repos/ and no flags but --paginate, --slurp, --jq, -q). Everything else is human-only — propose the exact command instead."
fi

# The gh calls left are allowed, but inside the sandbox of Claude Code gh
# cannot reach GitHub, and only a plain call runs outside of it. Any other
# form would fail with a misleading error, so it is denied with the reason.
# One simple command per line, without quoted text: a mention is no call.
if ! gh_lines="$(
  printf '%s\n' "$cmd" |
    sed -Ez \
      -e "s#\\\\\n# #g" \
      -e "s#'[^']*'|\"[^\"\$\`]*\"##g" \
      -e "s#2>&1##g" \
      -e "s#&&|\|\||;#\n#g"
)"
then
  gh_lines="$cmd"
fi

if printf '%s\n' "$gh_lines" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?gh([[:space:]]|\$)" &&
  printf '%s\n' "$gh_lines" |
  grep -Evq "^[[:space:]]*(\$|#|(cd|gh)([[:space:]][^&|<>()\`]*)?\$)"
then
  deny "Blocked by hook: this gh command would run inside the sandbox, where gh cannot reach GitHub. Call gh plainly: no pipe, no redirect (except 2>&1), no variable or path in front of its name, no other program in the same command except cd. Filter with --jq, and save or process the output in a second step."
fi

# --- Layer 4: fastlane mutating lanes and the dynamic `run` subcommand ------
# Deny only when a fastlane token AND one of the family tokens are both
# present; `fastlane test` etc. stay allowed. `run` is not a lane but the
# subcommand that executes arbitrary fastlane actions dynamically
# (eval-like), so it joins the family. Word boundaries keep flags like
# --release-notes from matching (leading/trailing `-` is not a boundary).
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?fastlane([\"']?)([[:space:]]|\$|[;&|)])"
then
  if printf '%s\n' "$cmd" |
    grep -Eq "(^|[^[:alnum:]_.-])(release(_[[:alnum:]_]*)?|promote|alpha|beta|run)([\"']?)([[:space:]]|\$|[;&|)])"
  then
    deny "Blocked by hook: the fastlane release/release_*/promote/alpha/beta lanes and the dynamic run subcommand commit, tag, push, upload to stores, submit for review, or execute arbitrary actions. Only Jakob runs them — propose the invocation instead."
  fi
fi

# --- Layer 5: project-specific production operations -----------------------
# Cloudflare Worker deploys, R2 uploads, Firebase production mutations and
# package publication are human-only operations. Safe local development,
# type generation and explicit dry-runs remain allowed.

# Package-manager scripts named deploy/deploy:* or publish/publish:*, plus
# the registry mutations unpublish and deprecate.
# --remote is included because it can be forwarded to an otherwise safe local
# script, e.g. `npm run dev -- --remote`.
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])(npm|pnpm|yarn|bun)(@[^[:space:]\"']+)?([\"']?)([[:space:]]|\$|[;&|)])"
then
  if printf '%s\n' "$cmd" |
    grep -Eq "(^|[^[:alnum:]_.-])((deploy|publish|unpublish|deprecate)(:[[:alnum:]_.-]+)?|--remote)([\"']?)([[:space:]]|\$|[;&|)])"
  then
    deny "Blocked by hook: package-manager deploy/publish/unpublish/deprecate/--remote commands may change external production state. Jakob runs them himself; propose the exact command instead."
  fi

  # `version <bump>` (npm, pnpm, yarn, bun pm) rewrites package.json AND, by
  # default, creates a git commit plus tag. Bare `npm version` (prints) and
  # `npm view <pkg> version` carry no bump argument and stay allowed.
  if printf '%s\n' "$cmd" |
    grep -Eq "(^|[[:space:]\"'])version([\"']?)([[:space:]]+-[^[:space:]]*)*[[:space:]]+([\"']?)((--)?(major|minor|patch|premajor|preminor|prepatch|prerelease|from-git|new-version)([\"']?)([[:space:]=]|\$|[;&|)])|v?[0-9]+\\.[0-9]+\\.[0-9]+)"
  then
    deny "Blocked by hook: a package-manager version bump creates a git commit and tag by default. Edit the version field in package.json directly instead — Jakob commits it himself."
  fi
fi

# Wrangler is fail-closed: only commands needed for local development and
# inspection pass. Unknown and future Wrangler subcommands are denied.
# Version-qualified npx forms such as `npx wrangler@latest deploy` are covered.
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?wrangler(@[^[:space:]\"']+)?([\"']?)([[:space:]]|\$|[;&|)])"
then
  # Even the otherwise allowed `wrangler dev` must not target remote bindings.
  if printf '%s\n' "$cmd" |
    grep -Eq "(^|[^[:alnum:]_.-])--remote([\"']?)([[:space:]]|\$|[;&|)])"
  then
    deny "Blocked by hook: Wrangler --remote may access production resources. Use local Wrangler development instead."
  fi

  # `#` as sed delimiter: the pattern itself contains a literal `@` (npx
  # version-qualified forms), which would terminate an @-delimited
  # expression early. If sed ever fails, fall back to the unstripped
  # command so the check stays fail-closed instead of matching against "".
  if ! wrangler_stripped="$(
    printf '%s\n' "$cmd" |
      sed -E "s#(^|[^[:alnum:]_.-])([^[:space:]]*/)?wrangler(@[^[:space:]\"']+)?([\"']?)[[:space:]]+([\"']?)(types|dev|--version|version|help|--help)([\"']?)([[:space:]]|\$|[;&|)])#\1__WRANGLEROK__\8#g"
  )"; then
    wrangler_stripped="$cmd"
  fi

  if printf '%s\n' "$wrangler_stripped" |
    grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?wrangler(@[^[:space:]\"']+)?([\"']?)([[:space:]]|\$|[;&|)])"
  then
    deny "Blocked by hook: only local/read-only Wrangler commands are allowed (types/dev/version/help). Deploys, secrets, uploads and unknown subcommands are human-only."
  fi
fi

# The repository's R2 uploader has an explicit safe dry-run mode and a
# production-writing --remote mode. Only the latter is denied.
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?upload_audio_to_r2\.dart([\"']?)([[:space:]]|\$|[;&|)])"
then
  if printf '%s\n' "$cmd" |
    grep -Eq "(^|[^[:alnum:]_.-])--remote([\"']?)([[:space:]]|\$|[;&|)])"
  then
    deny "Blocked by hook: upload_audio_to_r2.dart --remote uploads objects and the manifest to the live Cloudflare R2 bucket. Use --dry-run; Jakob performs the real upload."
  fi
fi

# Firebase Admin SDK CLI. All current commands mutate Firebase production
# state except sendPromoEmails when explicitly invoked with --dry-run.
# The CLI is recognized by a cli.ts/cli.js file token in ANY directory, so
# `cd firebase_admin_sdk/src && tsx cli.ts ...` and compiled output count.
firebase_admin_cli_pat="(^|[^[:alnum:]_.-])([^[:space:]]*/)?cli\\.(ts|js|mjs|cjs)([\"']?)([[:space:]]|\$|[;&|)])"

if printf '%s\n' "$cmd" | grep -Eq "$firebase_admin_cli_pat"; then
  if printf '%s\n' "$cmd" |
    grep -Eq "(^|[^[:alnum:]_.-])(createUser|verifyEmail|migrateToHostingLinks|rollbackToDynamicLinks|constructAndUploadRemoteConfig)([\"']?)([[:space:]]|\$|[;&|)])"
  then
    deny "Blocked by hook: this Firebase Admin CLI command changes production users, authentication configuration, or Remote Config. Only Jakob runs it."
  fi

  if printf '%s\n' "$cmd" |
    grep -Eq "(^|[^[:alnum:]_.-])sendPromoEmails([\"']?)([[:space:]]|\$|[;&|)])"
  then
    if ! printf '%s\n' "$cmd" |
      grep -Eq "(^|[[:space:]])([\"']?)--dry-run([\"']?)([[:space:]]|\$|[;&|)])"
    then
      deny "Blocked by hook: sendPromoEmails without --dry-run sends real emails. Use --dry-run; Jakob performs the real send."
    fi
  fi

  # Fail-closed for unknown and future commands, but only where the CLI is
  # certain to be this one: firebase_admin_sdk in the command or in the
  # session cwd. Elsewhere a cli.ts is some other project's CLI. Only
  # sendPromoEmails (its --dry-run is enforced above) and help pass. A cli
  # file followed by another word is an invocation with a subcommand;
  # `eslint src/cli.ts` has no such word and stays allowed.
  firebase_admin_ctx=0
  case "$cmd" in *firebase_admin_sdk*) firebase_admin_ctx=1 ;; esac
  case "$cwd_dir" in *firebase_admin_sdk*) firebase_admin_ctx=1 ;; esac

  if [ "$firebase_admin_ctx" = 1 ]; then
    if ! admin_cli_stripped="$(
      printf '%s\n' "$cmd" |
        sed -E "s#(^|[^[:alnum:]_.-])([^[:space:]]*/)?cli\\.(ts|js|mjs|cjs)[\"']?[[:space:]]+[\"']?(sendPromoEmails|--help|help)[\"']?([[:space:]]|\$|[;&|)])#\1__ADMINCLIOK__\5#g"
    )"; then
      admin_cli_stripped="$cmd"
    fi

    if printf '%s\n' "$admin_cli_stripped" |
      grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?cli\\.(ts|js|mjs|cjs)([\"']?)[[:space:]]+([\"']?)[[:alpha:]]"
    then
      deny "Blocked by hook: unknown Firebase Admin CLI command. Every command except sendPromoEmails --dry-run counts as a production mutation; only Jakob runs it."
    fi
  fi
fi

# Direct Firebase/FlutterFire production operations, including npx forms such
# as `npx firebase-tools@latest deploy`. Local emulators and read-only listing
# commands do not contain one of these mutating action tokens and remain valid.
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?(firebase|firebase-tools|flutterfire)(@[^[:space:]\"']+)?([\"']?)([[:space:]]|\$|[;&|)])"
then
  if printf '%s\n' "$cmd" |
    grep -Eq "(^|[^[:alnum:]_.-])(deploy|delete|disable|rollback|publish|distribute|create|install|uninstall|login|logout|set|unset|update|remove|push|add|configure)([\"']?)([[:space:]]|\$|[;&|)])"
  then
    deny "Blocked by hook: this Firebase/FlutterFire command may change production resources, authentication, users, configuration, or deployments. Only Jakob runs it."
  fi

  # Fail-closed on top (mirrors gh/Wrangler): the action-token list above
  # cannot keep up with the CLI (firestore:bulkdelete, auth:import,
  # hosting:clone, functions:secrets:destroy, flutterfire reconfigure, ...).
  # Only local emulators, *:list, *:get, functions:log and version/help
  # pass; every remaining firebase/firebase-tools/flutterfire token is
  # denied. If sed ever fails, fall back to the unstripped command.
  if ! firebase_stripped="$(
    printf '%s\n' "$cmd" |
      sed -E "s#(^|[^[:alnum:]_.-])([^[:space:]]*/)?(firebase|firebase-tools|flutterfire)(@[^[:space:]\"']+)?[\"']?[[:space:]]+[\"']?(emulators:start|emulators:exec|emulators:export|[[:alnum:]:]+:list|[[:alnum:]:]+:get|functions:log|--version|help|--help)[\"']?([[:space:]]|\$|[;&|)])#\1__FIREBASEOK__\6#g"
  )"; then
    firebase_stripped="$cmd"
  fi

  if printf '%s\n' "$firebase_stripped" |
    grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?(firebase|firebase-tools|flutterfire)(@[^[:space:]\"']+)?([\"']?)([[:space:]]|\$|[;&|)])"
  then
    deny "Blocked by hook: only local/read-only Firebase commands are allowed (emulators:start|exec|export, *:list, *:get, functions:log, version/help). Everything else is human-only — propose the exact command instead."
  fi
fi

# Direct package publication outside package-manager scripts.
if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])(dart|flutter)([\"']?)[[:space:]]+pub[[:space:]]+publish([\"']?)([[:space:]]|\$|[;&|)])"
then
  deny "Blocked by hook: pub publish is a public package release. Only Jakob runs publication commands."
fi

if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])(gem([\"']?)[[:space:]]+push|cargo([\"']?)[[:space:]]+publish)([\"']?)([[:space:]]|\$|[;&|)])"
then
  deny "Blocked by hook: package publication is human-only. Jakob performs public releases."
fi

# The apps of the nix-config flake switch this machine, deploy MainServer, or
# commit and push flake.lock. Their scripts run darwin-rebuild, deploy-rs and
# git internally, where no layer above can see them. Every app is denied:
# `nix run` with the app attribute in any flake-reference form
# (`.#apps.<system>.<app>` included) and the built executables by name.
# Building or evaluating an app (`nix build .#<app>`) carries no `run` token
# and stays allowed.
# NIX_CONFIG_APPS and NIX_CONFIG_APP_PROGRAMS are regex alternations that Nix
# generates from the flake's own `apps` output, so nothing is listed here.
nix_config_apps_reason="Blocked by hook: the apps of the nix-config flake (${NIX_CONFIG_APPS//|/, }) switch this machine, deploy MainServer, or commit and push flake.lock. Jakob runs them himself; propose the exact command instead. Building them (\`nix build .#<app>\`) is allowed."

if [ "$nix_run" = 1 ] &&
  printf '%s\n' "$cmd" |
  grep -Eq "#([[:alnum:]_.-]*\\.)?(${NIX_CONFIG_APPS})([\"']?)([[:space:]]|\$|[;&|)])"
then
  deny "$nix_config_apps_reason"
fi

if printf '%s\n' "$cmd" |
  grep -Eq "(^|[^[:alnum:]_.-])([^[:space:]]*/)?(${NIX_CONFIG_APP_PROGRAMS})([\"']?)([[:space:]]|\$|[;&|)])"
then
  deny "$nix_config_apps_reason"
fi

exit 0
