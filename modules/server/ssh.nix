{
  services.openssh = {
    enable = true;
    ports = [ 2222 ];
    settings = {
      PasswordAuthentication = true;
      KbdInteractiveAuthentication = true;
      PermitRootLogin = "prohibit-password";
      AllowUsers = [ "server" ];
    };
  };

  networking.firewall.allowedTCPPorts = [ 2222 ];
}
