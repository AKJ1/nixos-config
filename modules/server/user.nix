{ pkgs, inputs, username, ... }:
{
  imports = [
    inputs.home-manager.nixosModules.home-manager
  ];

  environment.systemPackages = with pkgs; [
    age
    sops
    ssh-to-age
  ];

  users.groups.render = { };


  users.users."ace" = {
    isNormalUser = true;
  };
  users.users.${username} = {
    isNormalUser = true;
    description = "Inference server user";
    extraGroups = [
      "llama"
      "networkmanager"
      "render"
      "video"
      "wheel"
    ];
    shell = pkgs.zsh;
    initialHashedPassword = "$6$da85bdb5f529cd10$xT4QzWQ6QAxzvclJGOcrABUwc0Cwn78ayTx2P1OWDVklO.oJzhasJHxJMknOdNiY2ZFm2LH9D57A1liFQM2U.0";
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAcQscMfJPuoiHZ33DpFLtK5gv+QhJWxpT93jWrRylQV ace@PrimeIncarnon"
    ];
  };
  nix.settings.allowed-users = [ "ace" "${username}" ];
  nix.settings.trusted-users = [ "ace" "${username}" ];
}
