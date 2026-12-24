{ ... }: {
  imports = [
    ./opencode.nix
    ./herdr.nix
    ./hermes.nix
    ./omp
  ];
  hermesAgent.enable  = true;
}
