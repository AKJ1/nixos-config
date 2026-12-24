# Qwen4 support for llama.cpp.
#
# Qwen4 (including the ISTA-DASLab GSQ-RCO GGUFs) needs llama.cpp from after
# ggml-org/llama.cpp#33626, merged 2026-12-03. nixpkgs' 1.1.0 tag is from
# 2026-11-26 and predates it, so build from the merge commit instead.
#
# The unstable package is used because its source layout (ui/apps/chat) matches
# current llama.cpp; 26.11 still builds the old tools/ui tree. ROCm libraries
# come from the evaluated package set so the gfx1200 overlay applies.
(final: super: {
  llama-cpp-rocm =
    (final.unstable.llama-cpp.override {
      rocmSupport = true;
      rocmPackages = final.rocmPackages;
    }).overrideAttrs
      (old: {
        version = "1.1.0-unstable-2026-12-03";
        src = final.fetchFromGitHub {
          owner = "ggml-org";
          repo = "llama.cpp";
          rev = "74e7f44650e264c311e777cd894e24f9847dc050";
          hash = "sha256-QTfC+ns6mpcopUj1INJJDOzUwyHCc6rikSFWNH5nrF0=";
        };
        # The locked `unstable` input still ships llama.cpp 1.0.0, whose UI
        # lives in tools/ui. 1.1.0+ (and this source) use ui/apps/chat.
        npmRoot = "ui/apps/chat";
        npmDepsHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";
        # New upstream tests target features that need model fixtures.
        doCheck = false;
      });

  # Avalon is a performance fork of llama.cpp for MoE models with experts in
  # system RAM. Pin it by full commit: the fork changes quickly and its custom
  # expert-cache kernels are not part of upstream llama.cpp.
  #
  # Avalon predates the upstream ui/apps/chat layout. The inference server only
  # needs the API, so skip the inherited Web UI npm build entirely rather than
  # pointing npmRoot at a directory Avalon does not have.
  llama-cpp-avalon =
    (final.unstable.llama-cpp.override {
      rocmSupport = true;
      rocmPackages = final.rocmPackages;
      rocmGpuTargets = [ "gfx1200" ];
    }).overrideAttrs
      (old: {
        pname = "llama-cpp-avalon";
        version = "0.0.0-unstable-2026-12-10";
        src = final.fetchFromGitHub {
          owner = "freriadoc";
          repo = "Avalon";
          rev = "26bffaeb466520c8a93b0e78d8604aead5e8c0eb";
          hash = "sha256-4Aj3qVFKT8isB86YnLocKbNpypPcnVG8gSFNxSw/dCQ=";
        };
        npmDeps = null;
        npmDepsHash = null;
        nativeBuildInputs = final.lib.remove final.unstable.npmHooks.npmConfigHook old.nativeBuildInputs;
        preConfigure = "";
        # The draft token lists for --spec-draft-vocab are runtime data, not
        # installed by the upstream install phase. postInstall runs from the
        # cmake build directory, so refer to the source tree explicitly.
        postInstall = (old.postInstall or "") + ''
          install -d $out/share/avalon/draft-vocab
          install -m444 "$src"/data/draft-vocab/*.bin $out/share/avalon/draft-vocab/
        '';
        cmakeFlags = old.cmakeFlags ++ [
          (final.lib.cmakeBool "LLAMA_BUILD_WEBUI" false)
        ];
        # Avalon's kernels are hardware-target-specific and upstream tests
        # require model fixtures that are not packaged here.
        doCheck = false;
      });
})
