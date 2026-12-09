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
})
