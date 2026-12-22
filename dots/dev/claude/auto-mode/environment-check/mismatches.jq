# Compares the lines that ../environment.nix declares with the built-in ones of Claude Code.
#
#   claude auto-mode defaults | jq --slurp --slurpfile declared <environment as JSON> -f mismatches.jq
#
# Prints nothing when they fit. Otherwise it fails with one line per mismatch. With --slurp it also
# runs when claude prints nothing, and fails then: jq skips the filter for an empty input otherwise.
#
# They fit when every built-in line is declared in its exact wording, either as kept (builtIn) or
# as replaced (replacing[].builtIn), and nothing is declared as built in that is not.

# The label a line starts with, e.g. **Trusted repo**. A line without one stands for itself.
def label_of: (capture("^(?<label>\\*\\*[^*]+\\*\\*)") | .label) // .;

if (.[0].environment | type) != "array" then
  "the output of `claude auto-mode defaults` has no list named environment\n" | halt_error(1)
else
  .
end
| .[0].environment as $builtIn
| $declared[0] as $declared
| ($declared.builtIn + ($declared.replacing | map(.builtIn))) as $declaredBuiltIn
| [
    ($builtIn - $declaredBuiltIn
      | map("built in, but not declared in this wording (new or reworded): " + .)),
    ($declaredBuiltIn - $builtIn
      | map("declared as built in, but not built in (removed or reworded): " + .)),
    ($declared.replacing | map(select((.builtIn | label_of) != (.replacement | label_of)))
      | map("the replacement has another label than the line it replaces: " + .replacement)),
    ($declared.added | map(label_of) | map(select(. as $label | $builtIn | map(label_of) | any(. == $label)))
      | map("in added, but a built-in line has this label, so it belongs to replacing: " + .)),
    ($declared.lines | map(label_of) | group_by(.) | map(select(length > 1) | .[0])
      | map("more than one line with this label would be in effect: " + .))
  ]
| add
| if length > 0 then
    (["autoMode.environment does not fit the built-in lines of this Claude Code:"] + . | join("\n") + "\n")
    | halt_error(1)
  else
    empty
  end
