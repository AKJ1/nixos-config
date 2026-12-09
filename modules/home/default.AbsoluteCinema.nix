{ ... }:
{
  imports = [
    ./default.nix
    ./unity.nix
    ./vicinae.nix
    ./llamacpp

    # ./packages/tex
    ./packages/cad
    ./packages/gaming
    # ./packages/gamedev
    ./packages/office
    # ./packages/webdev
    # ./rider.nix                     # C# JetBrain editor
    # ./unity.nix
  ];
}
