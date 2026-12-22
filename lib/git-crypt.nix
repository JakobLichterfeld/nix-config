{ lib }:
# What the .gitattributes files of this repository hand to git-crypt.
let
  root = toString ../.;
  toRelative = path: lib.removePrefix root (toString path);

  allFiles = lib.filesystem.listFilesRecursive ../.;
  attributeFiles = lib.filter (path: baseNameOf path == ".gitattributes") allFiles;

  # Patterns of the lines of a .gitattributes file that set a git-crypt filter
  patternsOf =
    file:
    lib.concatMap (
      line:
      let
        words = lib.filter (word: lib.isString word && word != "") (builtins.split "[[:space:]]+" line);
      in
      lib.optional (lib.any (lib.hasPrefix "filter=git-crypt") words) (lib.head words)
    ) (lib.splitString "\n" (builtins.readFile file));

  # Both follow the rules of .gitignore: a pattern without a slash matches at any depth below the
  # directory of its .gitattributes file, one with a slash is relative to that directory. A rule of
  # Claude Code is relative to the repository when it starts with a slash.
  toRulePath =
    directory: pattern:
    let
      anywhere = lib.hasPrefix "**/" pattern || !lib.hasInfix "/" pattern;
      name = lib.removePrefix "**/" pattern;
    in
    if anywhere then
      (if directory == "" then "**/${name}" else "${directory}/**/${name}")
    else
      "${directory}/${lib.removePrefix "/" pattern}";

  rulePaths = lib.unique (
    lib.concatMap (file: map (toRulePath (toRelative (dirOf file))) (patternsOf file)) attributeFiles
  );

  matches =
    file: rulePath:
    let
      parts = lib.splitString "**/" rulePath;
    in
    if lib.length parts == 1 then
      file == rulePath
    else
      lib.hasPrefix (lib.head parts) file && lib.hasSuffix "/${lib.last parts}" file;

  # Would match no file here, and its files would go missing without anyone noticing
  unsupported = lib.filter (
    rulePath: builtins.match "[^*?[]*([*][*]/)?[^*?[]*" rulePath == null
  ) rulePaths;
in
{
  # The patterns, as paths of permission rules of Claude Code
  inherit rulePaths;

  # The files that exist, relative to the repository and with a leading slash
  files =
    assert lib.assertMsg (unsupported == [ ]) ''
      lib/git-crypt.nix: only **/ is supported as a wildcard, not ${lib.concatStringsSep " " unsupported}
    '';
    lib.filter (file: lib.any (matches file) rulePaths) (map toRelative allFiles);
}
