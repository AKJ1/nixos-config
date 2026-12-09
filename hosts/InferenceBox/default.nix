{ ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./../../modules/server
  ];

  services.logind.settings.Login = {
    IdleAction = "ignore";
    HandleSuspendKey = "ignore";
    HandleHibernateKey = "ignore";
    HandleLidSwitch = "ignore";
  };

  powerManagement.cpuFreqGovernor = "schedutil";
}
