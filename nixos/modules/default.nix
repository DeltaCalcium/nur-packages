let
  modules = {
    skystats = ./services/skystats.nix;
  };
in
modules
// {
  # All modules of this repository
  default.imports = builtins.attrValues modules;
}
