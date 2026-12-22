#!/usr/bin/env bats
# The comparison of the declared lines with the built-in ones, ../mismatches.jq.

bats_require_minimum_version 1.5.0

# Compares an output of claude with declared lines (JSON object). A list that the object leaves out
# is empty, and lines is put together as in ../../environment.nix.
compare_output() {
  jq '{builtIn: [], replacing: [], added: []} + .
    | .lines = .builtIn + (.replacing | map(.replacement)) + .added' \
    <<<"$2" >"$BATS_TEST_TMPDIR/declared.json"
  run --separate-stderr jq --slurp --slurpfile declared "$BATS_TEST_TMPDIR/declared.json" \
    -f "$BATS_TEST_DIRNAME/../mismatches.jq" <<<"$1"
}

# Compares built-in lines (JSON list) with declared ones
compare() {
  compare_output "{\"environment\": $1}" "$2"
}

fits() {
  compare "$1" "$2"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ -z "$stderr" ]
}

# Fails unless the comparison does, with each of the further arguments in its message
differs() {
  compare "$1" "$2"
  [ "$status" -ne 0 ]
  shift 2
  for message in "$@"; do
    [[ "$stderr" == *"$message"* ]]
  done
}

@test "lines that are all declared fit, kept, replaced or added" {
  fits '["**A**: one", "**B**: one"]' '{"builtIn": ["**A**: one", "**B**: one"]}'
  fits '["**A**: one", "**B**: one"]' '{
    "builtIn": ["**A**: one"],
    "replacing": [{"builtIn": "**B**: one", "replacement": "**B**: two"}],
    "added": ["**C**: one"]
  }'
}

@test "lines without a label fit when they differ" {
  fits '["one", "two"]' '{"builtIn": ["one", "two"], "added": ["three"]}'
}

@test "a new built-in line is reported" {
  differs '["**A**: one", "**B**: one"]' '{"builtIn": ["**A**: one"]}' \
    'built in, but not declared in this wording (new or reworded): **B**: one'
}

@test "a built-in line that is gone is reported" {
  differs '["**A**: one"]' '{"builtIn": ["**A**: one", "**B**: one"]}' \
    'declared as built in, but not built in (removed or reworded): **B**: one'
}

@test "a reworded built-in line is reported in both wordings, kept or replaced" {
  differs '["**A**: new"]' '{"builtIn": ["**A**: old"]}' \
    '(new or reworded): **A**: new' '(removed or reworded): **A**: old'
  differs '["**A**: new"]' \
    '{"replacing": [{"builtIn": "**A**: old", "replacement": "**A**: mine"}]}' \
    '(new or reworded): **A**: new' '(removed or reworded): **A**: old'
}

@test "a replacement with another label is reported" {
  differs '["**A**: one"]' \
    '{"replacing": [{"builtIn": "**A**: one", "replacement": "**B**: two"}]}' \
    'another label than the line it replaces: **B**: two'
}

@test "an added line with the label of a built-in one is reported" {
  differs '["**A**: one"]' '{"builtIn": ["**A**: one"], "added": ["**A**: two"]}' \
    'it belongs to replacing: **A**'
}

@test "a label that would be in effect twice is reported" {
  differs '["**A**: one"]' \
    '{"builtIn": ["**A**: one"], "added": ["**B**: one", "**B**: two"]}' \
    'more than one line with this label would be in effect: **B**'
}

@test "every mismatch is reported at once" {
  differs '["**A**: one", "**B**: one"]' '{"builtIn": ["**A**: one", "**C**: one"]}' \
    '(new or reworded): **B**: one' '(removed or reworded): **C**: one'
}

@test "an output of claude without the list is reported" {
  for environment in null '"one"' '{}'; do
    differs "$environment" '{"builtIn": ["**A**: one"]}' 'has no list named environment'
  done
}

# jq does not run a filter without an input, so nothing would be compared
@test "an empty output of claude is reported" {
  compare_output '' '{"builtIn": ["**A**: one"]}'
  [ "$status" -ne 0 ]
  [[ "$stderr" == *'has no list named environment'* ]]
}
