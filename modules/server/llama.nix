{
  lib,
  pkgs,
  ...
}:
let
  modelDir = "/var/lib/llama-cpp/models";
  modelFile = "${modelDir}/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf";
  fetchModels = pkgs.callPackage ../../pkgs/qwen4-models { };

  # Keep both engines on the same model, port, and context while manually
  # comparing them. Avalon's --fit defaults place the dense weights on the GPU
  # and the experts/cache in host memory, so it must not receive -ngl here.
  avalonArgs = [
    "--host"
    "0.0.0.0"
    "--port"
    "8080"
    "--model"
    modelFile
    "--ctx-size"
    "131072"
    "--parallel"
    "2"
    # --fit is Avalon's model/expert placement pass (on by default, but keep it
    # explicit so the intent survives a pinned-source change). The 1 GiB target
    # margin is also the amount kept out of the MoE expert cache; the pinned
    # default of 300 MiB was exhausted by decode/prefetch and caused a ROCm OOM
    # when OpenCode issued the next request.
    "--fit"
    "on"
    "--fit-target"
    "1024"
    "--batch-size"
    "2048"
    "--ubatch-size"
    "2048"
    "-ncmoe"
    "8"
    "--flash-attn"
    "on"
    "--cache-type-k"
    "q8_0"
    "--cache-type-v"
    "q8_0"
    "--jinja"
  ];

  llamaServiceConfig = {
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
      # RDNA4/ROCm opens several hardware queues by default. On gfx1200 that
      # causes unstable submissions and has produced SIGSEGVs inside the HIP
      # runtime during prompt processing. One queue is the documented
      # single-GPU workaround and also avoids the idle-busy GPU issue.
      "GPU_MAX_HW_QUEUES=1"
    ];
  };

  mkEngineSwitch =
    name: target: other:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [
        pkgs.coreutils
        pkgs.curl
        pkgs.systemd
      ];
      text = ''
        target=${lib.escapeShellArg target}
        other=${lib.escapeShellArg other}

        as_root() {
          if [ "$(id -u)" -eq 0 ]; then
            "$@"
          else
            sudo "$@"
          fi
        }

        echo "Stopping $other..."
        as_root systemctl stop "$other" || true

        echo "Starting $target..."
        as_root systemctl start "$target"

        for _ in $(seq 1 300); do
          if curl --fail --silent --max-time 2 \
            http://127.0.0.1:8080/health >/dev/null 2>&1; then
            echo "$target is serving http://192.168.1.140:8080"
            exit 0
          fi

          if ! systemctl is-active --quiet "$target"; then
            echo "$target failed to start:" >&2
            as_root journalctl -u "$target" -n 80 --no-pager >&2
            exit 1
          fi

          sleep 1
        done

        echo "Timed out waiting for $target to become healthy:" >&2
        as_root journalctl -u "$target" -n 80 --no-pager >&2
        exit 1
      '';
    };

  activateAvalon = mkEngineSwitch "activate-avalon" "llama-avalon" "llama-cpp";
  activateLlama = mkEngineSwitch "activate-llama" "llama-cpp" "llama-avalon";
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

  # Expose the downloader and both servers for manual testing. The switch
  # helpers stop the inactive engine first because both bind port 8080.
  #
  #   sudo activate-avalon
  #   sudo activate-llama
  environment.systemPackages = [
    fetchModels
    pkgs.llama-cpp-avalon
    activateAvalon
    activateLlama
  ];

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
      cache-type-k = "q8_0";
      cache-type-v = "q8_0";
      ctx-size = 131072;
      n-cpu-moe = "12";
      parallel = 2;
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
    conflicts = [ "llama-avalon.service" ];
    serviceConfig = llamaServiceConfig;
  };

  # Not wanted by multi-user.target: it is a manual A/B engine selected with
  # `activate-avalon`. The stock llama.cpp service remains the boot default
  # until Avalon has passed manual testing.
  systemd.services.llama-avalon = {
    description = "Avalon llama.cpp HTTP server (manual A/B engine)";
    wants = [
      "network-online.target"
      "llama-model-bootstrap.service"
    ];
    after = [
      "network-online.target"
      "llama-model-bootstrap.service"
    ];
    conflicts = [ "llama-cpp.service" ];
    startLimitIntervalSec = 0;
    serviceConfig = llamaServiceConfig // {
      ExecStart = lib.escapeShellArgs ([ "${pkgs.llama-cpp-avalon}/bin/llama-server" ] ++ avalonArgs);
      Restart = "on-failure";
      RestartSec = 10;
      StateDirectory = "llama-cpp";
      CacheDirectory = "llama-cpp";
      WorkingDirectory = "/var/lib/llama-cpp";
      TimeoutStartSec = "infinity";
    };
  };
}
