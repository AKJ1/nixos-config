{ host, ... }:
{
  networking = {
    hostName = host;
    networkmanager.enable = true;
    firewall = {
      enable = true;
      allowedTCPPorts = [ 2222 8080 ];
    };
  };
}
