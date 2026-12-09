# AMD RDNA4 (gfx1200, e.g. RX 9060 XT) target support for ROCm.
#
# nixpkgs' ROCm packages do not build kernels for gfx1200 by default, so HIP
# workloads (llama.cpp, PyTorch, ...) fail to find a compatible code object at
# runtime. `clr.localGpuTargets` controls the target list used by the ROCm
# libraries; the extra `gpuTargets` entry keeps dependents that inspect
# passthru in sync.
(final: super: {
  rocmPackages = super.rocmPackages // rec {
    clr =
      (super.rocmPackages.clr.override {
        localGpuTargets = [ "gfx1200" ]; # 9060XT = gfx1200, 6800xt = gfx1030
      }).overrideAttrs
        (oldAttrs: {
          passthru = oldAttrs.passthru // {
            gpuTargets = oldAttrs.passthru.gpuTargets ++ [ "gfx1200" ]; # 9060XT = gfx1200, 6800xt = gfx1030
          };
        });

    rocblas = super.rocmPackages.rocblas.override { clr = clr; };
    rocsparse = super.rocmPackages.rocsparse.override { clr = clr; };
    rocsolver = super.rocmPackages.rocsolver.override { clr = clr; };
  };
})
