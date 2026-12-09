# Reuses the AbsoluteCinema disk layout: this host is the same machine, switched
# to the server generation. UUIDs are intentionally identical to
# hosts/desktop-AbsoluteCinema/hardware-configuration.nix.
{
  lib,
  modulesPath,
  ...
}:

{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  boot.initrd.availableKernelModules = [
    "xhci_pci"
    "ahci"
    "nvme"
    "usbhid"
    "usb_storage"
    "sd_mod"
  ];
  boot.initrd.kernelModules = [ "amdgpu" ];
  boot.kernelModules = [ "amdgpu" ];
  boot.extraModulePackages = [ ];

  fileSystems."/" = {
    device = "/dev/disk/by-uuid/bf56e52e-e234-4c0f-b2b6-97e5d0aea195";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/F7AD-FD2D";
    fsType = "vfat";
    options = [
      "fmask=0077"
      "dmask=0077"
    ];
  };

  fileSystems."/home" = {
    device = "/dev/disk/by-uuid/3aadc27e-e412-453c-80bc-02ce43f39cb4";
    fsType = "ext4";
  };

  swapDevices = [
    { device = "/dev/disk/by-uuid/35170f36-6870-415b-8a32-3f6c69706371"; }
  ];

  networking.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
