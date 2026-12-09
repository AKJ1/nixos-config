{ pkgs, username, ... }:
{
  users.groups.render = { };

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
    # Console/sudo fallback only; SSH is key-only. Password is "inference"
    # until changed with `passwd`; the hash is not secret-bearing.
    initialHashedPassword = "$6$da85bdb5f529cd10$xT4QzWQ6QAxzvclJGOcrABUwc0Cwn78ayTx2P1OWDVklO.oJzhasJHxJMknOdNiY2ZFm2LH9D57A1liFQM2U.0";
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAcQscMfJPuoiHZ33DpFLtK5gv+QhJWxpT93jWrRylQV ace@PrimeIncarnon"
    ];

    nix.settings.trusted-users = [ "${username}" ];
  };
}
