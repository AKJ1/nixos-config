{
  pkgs,
  ...
}:
{
  services.blueman.enable = true;
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        # Shows battery charge of connected devices on supported
        # Bluetooth adapters. Defaults to 'false'.
        Experimental = true;
        # When enabled other devices can connect faster to us, however
        # the tradeoff is increased power consumption. Defaults to
        # 'false'.
        FastConnectable = true;
        # If a peer loses its half of the bond (the WH-1000XM5 does this
        # after a failed authentication, which surfaces as
        # br-connection-key-missing), let it re-pair without a prompt
        # instead of staying stuck until manually forgotten/re-paired.
        JustWorksRepairing = "always";
      };
      Policy = {
        # Enable all controllers when they are found. This includes
        # adapters present on start as well as adapters that are plugged
        # in later on. Defaults to 'true'.
        AutoEnable = true;
      };
    };
  };

  # MediaTek MT7922 (0e8d:0616) sits on the AMD PCH xHCI (1022:43f7).
  # That controller can fail to resume ("xHC error in resume, USBSTS
  # 0x401, Reinit") and re-enumerate the radio as hci1 while bluetoothd
  # keeps using the dead hci0, dropping the BR/EDR link keys. Keep the
  # radio out of runtime suspend and rebind cleanly after resume.
  boot.extraModprobeConfig = ''
    options btusb enable_autosuspend=0
  '';
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="0e8d", ATTR{idProduct}=="0616", TEST=="power/control", ATTR{power/control}="on"
  '';
  powerManagement.resumeCommands = ''
    ${pkgs.systemd}/bin/systemctl restart bluetooth.service
  '';
}
