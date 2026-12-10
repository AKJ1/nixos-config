{
  lib,
  pkgs,
  ...
}:
let
  modelDir = "/var/lib/llama-cpp/models";
  modelFile = "${modelDir}/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf";
  fetchModels = pkgs.callPackage ../../pkgs/qwen4-models { };

  # Avalon is the only engine that can load this repack (the routed experts use
  # its own IQ4_K / IQ5_K / IQ6_K type ids), so it gets a model directory of its
  # own instead of sharing the stock IQ3_S files.
  avalonModelDir = "${modelDir}/avalon";
  avalonModelFile = "${avalonModelDir}/Qwen4-35B-A3B-Avalon-IQ4K-00001-of-00003.gguf";
  avalonDraftFile = "${avalonModelDir}/MTP/mtp-Qwen4-35B-A3B-shared-Q8_0.gguf";
  fetchAvalonModels = pkgs.callPackage ../../pkgs/avalon-models { };
  # The per-language draft token lists ship in Avalon's source tree.
  avalonDraftVocab = "${pkgs.llama-cpp-avalon}/share/avalon/draft-vocab/en-fr.bin";

  # Keep both engines on the same port, alias, and context while manually
  # comparing them. Avalon's --fit defaults place the dense weights on the GPU
  # and the experts/cache in host memory, so it must not receive -ngl here.
  avalonArgs = [
    "--host"
    "0.0.0.0"
    "--port"
    "8080"
    # Stable OpenAI model id: the client config must not depend on which
    # engine (and therefore which GGUF path) is currently active.
    "--alias"
    "qwen4-35b-a3b"
    "--model"
    avalonModelFile
    "--ctx-size"
    "131072"
    # One slot: its n_ctx is the full 131072 (the client's limit), and the
    # second slot's compute buffers were pure VRAM overhead for one agent.
    "--parallel"
    "1"
    # --fit is Avalon's model/expert placement pass (on by default, but keep it
    # explicit so the intent survives a pinned-source change). The target margin
    # is also the amount kept out of the MoE expert cache. 2 GiB covers decode/
    # prefetch plus the MTP draft head, which fit does not measure; the pinned
    # default of 300 MiB was exhausted by decode/prefetch and caused a ROCm OOM
    # when OpenCode issued the next request.
    "--fit"
    "on"
    "--fit-target"
    "2048"
    # Prefill graphs above 128 tokens hang on this build (gfx1200, ROCm 7.2.4):
    # GPU pinned at 100%, n_prompt_tokens_processed stays 0, main thread spins.
    # 128-token ubatches take the working path; prefill is ~32 t/s either way on
    # this 16 GB-RAM box, so the smaller batch costs little. Revisit when the
    # >128-token graph is fixed upstream.
    "--batch-size"
    "128"
    "--ubatch-size"
    "128"
    # Do NOT add -cmoe/-ncmoe here: they set user tensor_buft_overrides, which
    # makes Avalon's --fit abort ("already set by user") and the loader then
    # tries to put the dense part and the 15 GiB PLE table on the GPU. Expert
    # placement is fit's job; cap the GPU expert cache with --moe-cache (MiB)
    # instead if it takes too much VRAM.
    "--flash-attn"
    "on"
    "--cache-type-k"
    "q8_0"
    "--cache-type-v"
    "q8_0"
    "--jinja"
    # MTP speculative decoding with the shared Q8_0 draft head. The draft may
    # only propose tokens from the en-fr list, which keeps each draft step
    # cheap; two draft tokens is the model card's measured optimum.
    "--spec-draft-model"
    avalonDraftFile
    "--spec-type"
    "draft-mtp"
    "--spec-draft-n-max"
    "2"
    "--spec-draft-vocab"
    avalonDraftVocab
    "--spec-draft-ubatch-size"
    "1024"
    "--cache-type-k-draft"
    "q8_0"
    "--cache-type-v-draft"
    "q8_0"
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
    # Both engines register host memory with the GPU driver; a swapped-out
    # expert page is a GPU fault or a multi-second stall.
    MemorySwapMax = "0";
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
    name: target: other: hint:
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

        ${hint}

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

  activateAvalon = mkEngineSwitch "activate-avalon" "llama-avalon" "llama-cpp" ''
    if [ ! -f ${lib.escapeShellArg avalonModelFile} ]; then
      echo "Avalon GGUF missing: the first start downloads ~37 GiB."
      echo "Follow it with: journalctl -fu llama-avalon-model-bootstrap"
    fi
  '';
  activateLlama = mkEngineSwitch "activate-llama" "llama-cpp" "llama-avalon" "";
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

  # What Avalon's installer writes to /etc/sysctl.d/99-avalon-mem.conf. The
  # expert arena is registered with the GPU driver; kernel compaction can move
  # those pages, which the driver reports as GPU page faults or multi-second
  # stalls. The watermark settings keep free memory for the arena's O_DIRECT
  # reads instead of letting page cache fill everything.
  boot.kernel.sysctl = {
    "vm.compaction_proactiveness" = 0;
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 30;
  };

  # Expose the downloaders and both servers for manual testing. The switch
  # helpers stop the inactive engine first because both bind port 8080.
  #
  #   sudo activate-avalon
  #   sudo activate-llama
  environment.systemPackages = [
    fetchModels
    fetchAvalonModels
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

  # Only pulled in by llama-avalon.service: the stock engine never needs the
  # Avalon-only repack, and the download is ~37 GiB.
  systemd.services.llama-avalon-model-bootstrap = {
    description = "Download Qwen4-35B-A3B Avalon GGUF files if missing";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    startLimitIntervalSec = 0;
    script = "${fetchAvalonModels}/bin/fetch-avalon-models";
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
      # Same OpenAI model id as the Avalon engine, so clients keep working
      # when switching engines with activate-avalon / activate-llama.
      alias = "qwen4-35b-a3b";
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
      "llama-avalon-model-bootstrap.service"
    ];
    after = [
      "network-online.target"
      "llama-avalon-model-bootstrap.service"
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
