# Tracks the latest kiro-cli release ahead of nixpkgs. The release manifest is
# fetched at evaluation time (cached for tarball-ttl, default 1 hour; the
# cached copy is used when offline), so every rebuild picks up new releases.
# If nixpkgs catches up or passes the latest release, its package is used as-is.
final: prev:
let
  base = "https://desktop-release.q.us-east-1.amazonaws.com";
  manifest = builtins.fromJSON (builtins.readFile (builtins.fetchurl "${base}/latest/manifest.json"));
  system = prev.stdenv.hostPlatform.system;
  arch = {
    x86_64-linux = "x86_64";
    aarch64-linux = "aarch64";
  }.${system} or null;
  matches = builtins.filter (
    p:
    p.os == "linux"
    && p.fileType == "tarGz"
    && p.variant == "headless"
    && p.architecture == arch
    && !(prev.lib.hasInfix "musl" p.targetTriple)
  ) manifest.packages;
  pkg = builtins.head matches;
in
{
  kiro-cli-unwrapped =
    if matches != [ ] && prev.lib.versionOlder prev.kiro-cli-unwrapped.version manifest.version then
      prev.kiro-cli-unwrapped.overrideAttrs (_: {
        version = manifest.version;
        src = prev.fetchurl {
          url = "${base}/${pkg.download}";
          sha256 = pkg.sha256;
        };
      })
    else
      prev.kiro-cli-unwrapped;
}
