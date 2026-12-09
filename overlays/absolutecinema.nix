(
  final: super:
  let
    bubblewrap_legacy = super.bubblewrap.overrideAttrs (old: {
      name = "bubblewrap-0.10.0";
      src = super.fetchzip {
        url = "https://github.com/containers/bubblewrap/archive/refs/tags/v0.10.0.tar.gz";
        hash = "sha256-HYJoX7DnAwHCgxCzTYGJlc4RodbVP6hutK065AmGSl0=";
      };
      version = "0.10.0";
      NIX_CFLAGS_COMPILE = (old.NIX_CFLAGS_COMPILE or [ ]) ++ [ "-std=gnu17" ];
    });
    fhsenv_legacy = super.buildFHSEnv.override { bubblewrap = bubblewrap_legacy; };
  in
  (import ./rocm-gfx1200.nix) final super
  // {
    steam = super.steam.override {
      buildFHSEnv = fhsenv_legacy;
    };
  }
)
