{
  lib,
  pkgs,
  ...
}:
let
  modelDir = "/var/lib/llama-cpp/models";
  modelFile = "${modelDir}/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf";
  fetchModels = pkgs.callPackage ../../pkgs/qwen4-models { };
in
{
  users.groups.llama = { };
  users.users.llama = {
    isSystemUser = true;
    group = "llama";
    home = "/var/lib/llama-cpp";
    createHome = false;
    description = "llama.cpp service user";
  };

  # Expose the downloader for manual runs:
  #   sudo systemctl restart llama-model-bootstrap
  environment.systemPackages = [ fetchModels ];

  systemd.services.llama-model-bootstrap = {
    description = "Download Qwen4-35B-A3B GGUF files if missing";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    startLimitIntervalSec = 0;
    script = "${fetchModels}/bin/fetch-qwen4-models";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      User = "llama";
      Group = "llama";
      StateDirectory = "llama-cpp";
      StateDirectoryMode = "0750";
      WorkingDirectory = "/var/lib/llama-cpp";
      TimeoutStartSec = "infinity";
      Restart = "on-failure";
      RestartSec = 60;
    };
  };

  services.llama-cpp = {
    enable = true;
    package = pkgs.llama-cpp-rocm;
    openFirewall = true;
    settings = {
      host = "0.0.0.0";
      port = 8080;
      model = modelFile;
      n-gpu-layers = 99;
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
      ctx-size = 262144;
      flash-attn = "on";
      jinja = true;
    };
  };

  systemd.services.llama-cpp = {
    wants = [
      "network-online.target"
      "llama-model-bootstrap.service"
    ];
    after = [
      "network-online.target"
      "llama-model-bootstrap.service"
    ];
    serviceConfig = {
      # The NixOS module defaults to DynamicUser, which cannot reliably access
      # /dev/kfd and the model directory shared with the bootstrap unit.
      DynamicUser = lib.mkForce false;
      User = "llama";
      Group = "llama";
      SupplementaryGroups = [
        "render"
        "video"
      ];
      PrivateUsers = lib.mkForce false;
      Environment = lib.mkForce [
        "LLAMA_CACHE=/var/cache/llama-cpp"
        "HSA_OVERRIDE_GFX_VERSION=12.0.0"
      ];
    };
  };
}
