{ pkgs, ... }:
{
  # No X/Wayland session on this host; graphics support is here for ROCm.
  hardware.graphics.enable = true;
  hardware.amdgpu.initrd.enable = true;
  hardware.amdgpu.opencl.enable = true;

  boot.initrd.kernelModules = [ "amdgpu" ];
  boot.kernelModules = [ "amdgpu" ];

  # RX 9060 XT reports gfx1200; ROCm's default target list often needs this.
  environment.variables.HSA_OVERRIDE_GFX_VERSION = "12.0.0";

  environment.systemPackages = with pkgs; [
    clinfo
    rocmPackages.rocminfo
    rocmPackages.rocm-smi
  ];
}
