# SPDX-License-Identifier: MIT OR Apache-2.0
# Resolve the portable CPU package-entry shape into platform-native package names. Entries carry
# both names independently because a NixOS-native option can replace a package entirely on one
# plane (microcode is the current example).
{ lib }:
let
  present = field: entries:
    lib.filter (entry: (entry.${field} or null) != null) entries;

  names = field: entries:
    lib.unique (map (entry: entry.${field}) (present field entries));
in
{
  packageNames = entries: names "nixpkgs" entries;
  archPackages = entries: names "arch" entries;
}
