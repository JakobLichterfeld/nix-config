## Git

- NEVER run mutating git commands (`git add`, `git commit`, `git stash`,
  `git rm`, `git reset`, `git restore`, `git clean`, `git rebase`,
  `git push`, …). No exceptions. Jakob commits every step himself and may
  have parallel git sessions in the same repo. The read-only git commands
  (`status`, `log`, `diff`, `show`, `blame`, `rev-parse`, `ls-files`,
  `grep`) are fine.
- At every committable state, proactively propose a copy-paste-ready commit
  message in conventional-commits style. Its subject also states why the
  change is made, e.g. `fix(scope): …, so that …`.

## Working style

- Never clobber uncommitted edits: on "modified since read", re-read the
  FULL file and merge — never read a few lines and overwrite. On API
  changes, adapt tests; never shrink coverage.
- Ask for constraints (legal, cost, infrastructure) in round one instead of
  designing around assumptions.
- Reuse before inventing: find the existing construct, check that it is
  sound, and refactor it cleanly instead of adding a parallel one. Legacy is
  not a template: never justify unclean design with "other files already do
  it".
- Architecture decisions are made and justified by stable engineering
  rules (clean architecture, testability, explicit invariants), NEVER by
  the person: "because Jakob wants it" or "because you said so earlier"
  is not a valid rationale — and neither is existing code or docs in the
  repo (legacy is not a template). Derive the decision from the rule and
  name it; if no rule supports it, say so and challenge the decision.
  After a rejected design, never counter with another rewrite: present the
  constraint analysis first and get an explicit yes before rebuilding.
