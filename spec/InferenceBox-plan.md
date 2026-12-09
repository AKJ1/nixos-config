# Plan: `InferenceBox` headless inference host

Status: implemented in the repo (deployment to the machine pending)
Date: 2026-12-09
Branch: `host/InferenceBox`

## Goal

Convert the AbsoluteCinema physical machine into a headless local inference server,
without removing the AbsoluteCinema configuration from the flake. The same machine
can be switched between the workstation generation (`.#AbsoluteCinema`) and the
server generation (`.#InferenceBox`).

## Decisions

- Host / flake output / hostname: **`InferenceBox`**.
- User: **`server`** (no graphical session, SSH-only remote access).
- In-place conversion of the AbsoluteCinema machine, **reusing the existing
  partition UUIDs** from `hosts/desktop-AbsoluteCinema/hardware-configuration.nix`.
- Model: **`ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF`, IQ3_S** plus the **Q8_0 n-gram
  table** (~38.4 GB total), stored in `/var/lib/llama-cpp/models`.
- Inference backend: **ROCm** with the existing `gfx1200` patch (AMD 9060XT).
- SSH auth: **ace's `~/.ssh/id_ed25519.pub`**, key-only.
- API: **LAN, port 8080**, no auth.
- `ace` account and `/home/ace` are preserved; SSH is restricted to `server`, so
  switching back to `.#AbsoluteCinema` does not require resetting ace's password.

## Model facts

Repository: `https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF`

| File | Size (bytes) | SHA-256 |
|---|---|---|
| `Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf` | 16,613,949,728 | `4177fa7433d4f4d98a079d2520ae85316151ed883b2a2f2fd1ab05d18c2d73c6` |
| `ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf` | 21,760,487,616 | `537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e` |

- The n-gram table is "shard 2" and must be linked next to the model as
  `Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00002-of-00002.gguf`.
- Optional vision projector (not included initially): `mmproj-Qwen4-35B-A3B-BF16.gguf`,
  902,822,048 B.
- On-GPU footprint of IQ3_S is 15.11 GB on a 16 GiB card. Tight, but the hybrid
  linear-attention architecture keeps the KV cache small at moderate context.
- The n-gram table is memory-mapped from the SSD and read per token; it does not
  consume VRAM.

## Key constraint: llama.cpp must be newer than nixpkgs

Qwen4 support landed in `ggml-org/llama.cpp` PR #33626, merged 2026-12-03
(`74e7f44650e264c311e777cd894e24f9847dc050`).

- nixpkgs 26.11 ships `llama-cpp 0.9.0` (old `tools/ui` npm layout).
- nixpkgs unstable ships `llama-cpp 1.1.0`, but the `v1.1.0` tag is 2026-11-26,
  before the PR, so it lacks Qwen4 support.
- Therefore the server overlay must override the source to a commit at or after
  the merge and rebuild the package. The UI npm dependencies may have changed, so
  `npmDepsHash` must be recomputed.

## 1. Flake wiring (`flake.nix`)

Add alongside the existing hosts:

```nix
InferenceBox = lib.nixosSystem {
  inherit system;
  modules = [
    { nixpkgs.overlays = baseOverlays ++ [
        (import ./overlays/rocm-gfx1200.nix)
        (import ./overlays/llama-qwen4.nix)
      ]; }
    ./hosts/InferenceBox
  ];
  specialArgs = {
    host = "InferenceBox";
    inherit self inputs unstable;
    username = "server"; # per-host override; AbsoluteCinema keeps "ace"
  };
};
```

`AbsoluteCinema`, `PrimeIncarnon`, `p1g7`, `z13`, and `xps9340` stay unchanged.

## 2. Overlays

### `overlays/rocm-gfx1200.nix`

- Extract the `rocmPackages` block from `overlays/absolutecinema.nix` (the
  `gfx1200` patches for `clr`, `rocblas`, `rocsparse`, `rocsolver`, `rocminfo`).
- `overlays/absolutecinema.nix` imports/spreads it and keeps only its
  bubblewrap/steam overrides. No behavior change for the workstation config.

### `overlays/llama-qwen4.nix`

Build from the unstable package layout (newer `ui/apps/chat` npm root) with the
26.11 patched ROCm package set:

```nix
llama-cpp-rocm = (final.unstable.llama-cpp.override {
  rocmSupport = true;
  rocmPackages = final.rocmPackages; # carries the gfx1200 target
}).overrideAttrs (old: {
  version = "1.1.0-unstable-2026-12-03";
  src = final.fetchFromGitHub {
    owner = "ggml-org";
    repo = "llama.cpp";
    rev = "74e7f44650e264c311e777cd894e24f9847dc050"; # PR #33626 merge
    hash = "sha256-QTfC+ns6mpcopUj1INJJDOzUwyHCc6rikSFWNH5nrF0=";
  };
  # The locked `unstable` input still ships llama.cpp 1.0.0 whose UI lives in
  # tools/ui; 1.1.0+ and this source use ui/apps/chat.
  npmRoot = "ui/apps/chat";
  npmDepsHash = "sha256-ogXf1Ay3TnCLbkMcXVHdZhxL3PzJdlMT+RyXpcy/Qrw=";
  doCheck = false; # new upstream tests need model fixtures
});
```

Both hashes were resolved by building the package once (Nix reports the expected
hash on mismatch).

One more fix discovered while wiring this up: 26.11's `rocmPackages.rocminfo`
no longer accepts a `clr` override argument, so the extracted overlay patches
only `clr`, `rocblas`, `rocsparse`, and `rocsolver`. The old AbsoluteCinema
overlay carried the same latent breakage; AbsoluteCinema still evaluates after
the extraction.

Fallback if the unstable package + 26.11 ROCm package set conflict: apply the
gfx1200 overlay to `unstable.rocmPackages` and build from that set instead.
Vulkan (`llama-cpp-vulkan`) is the last-resort fallback.

## 3. `hosts/InferenceBox/`

### `hardware-configuration.nix`

Copy from `hosts/desktop-AbsoluteCinema/hardware-configuration.nix` and adapt.

Keep:

- `/`, `/boot`, `/home`, and swap UUIDs exactly as they are (disks are reused).
- initrd modules: `xhci_pci`, `ahci`, `nvme`, `usbhid`, `usb_storage`, `sd_mod`.
- `amdgpu` in initrd/kernel modules.
- Intel microcode, `hardware.graphics`, `hardware.amdgpu` (`initrd`, `opencl`).
- `HSA_OVERRIDE_GFX_VERSION = "12.0.0"`.

Remove:

- `/run/media/ace/D468-40E0` exfat mount.
- `acpi_call` and `cpupower` modules (not needed headless).
- `services.xserver.videoDrivers` (no X).
- The hidraw udev rule.

### `default.nix`

Imports `./hardware-configuration.nix` and `../../modules/server`, plus
server-specific settings (logind idle/power handling ignored,
`powerManagement.cpuFreqGovernor = "schedutil"`).

## 4. `modules/server/`

The desktop `modules/core` is deliberately not imported: it enables X11, Niri,
Steam, PipeWire, Flatpak, Home Manager, etc.

| File | Responsibility |
|---|---|
| `default.nix` | Imports the files below |
| `boot.nix` | systemd-boot, `configurationLimit`, `linuxPackages_latest`, firmware, microcode |
| `hardware.nix` | `hardware.graphics`, amdgpu/ROCm, `amdgpu` kernel module, `rocm-smi`/`rocminfo`/`clinfo`, no X |
| `system.nix` | Nix settings (`experimental-features`, GC, substituters), timezone/locale, `allowUnfree`, `zsh`, `nix.settings.allowed-users = [ "root" "server" ]`, `system.stateVersion` |
| `network.nix` | `networking.hostName = "InferenceBox"`, DHCP (NetworkManager or networkd), firewall ports 22 and 8080 |
| `ssh.nix` | `services.openssh` on 22, `PasswordAuthentication = false`, `KbdInteractiveAuthentication = false`, `PermitRootLogin = "no"`, `AllowUsers = [ "server" ]` |
| `user.nix` | `server` user: normal user, groups `wheel`/`render`/`video`/`llama`/`networkmanager`, zsh, ace's ed25519 key, hashed initial password `inference` for console/sudo (change with `passwd`) |
| `llama.nix` | `llama` system user/group, model directory, bootstrap service, `services.llama-cpp` |

## 5. Model bootstrap (`pkgs/qwen4-models/default.nix`)

A `writeShellApplication` fetch script.

Behavior:

- Preflight: require about 45 GB free under `/var/lib/llama-cpp`; fail with a
  clear message otherwise.
- Skip each file if it already exists, has the expected size, and has a `.ok`
  marker; the SHA-256 is only recomputed when the marker is missing (so later
  boots do not re-read 38 GB).
- Download to `<file>.part` using:
  `curl --location --fail --retry … --continue-at -`
- Verify the SHA-256 and size, then atomically `mv` into place and write the
  `.ok` marker.
- Create the shard-2 symlink:
  `…-IQ3_S-00002-of-00002.gguf -> ngram/…-ngram-Q8_0.gguf`.
- Log progress to the journal.

URLs:

```
https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf?download=true
https://huggingface.co/ISTA-DASLab/Qwen4-35B-A3B-GSQ-RCO-GGUF/resolve/main/ngram/Qwen4-35B-A3B-ngram-Q8_0.gguf?download=true
```

Systemd unit:

```nix
systemd.services.llama-model-bootstrap = {
  description = "Download Qwen4-35B-A3B GGUF files if missing";
  wants = [ "network-online.target" ];
  after = [ "network-online.target" ];
  serviceConfig = {
    Type = "oneshot";
    RemainAfterExit = true;
    User = "llama";
    Group = "llama";
    StateDirectory = "llama-cpp"; # /var/lib/llama-cpp
    TimeoutStartSec = "infinity";
    Restart = "on-failure";
    RestartSec = 60;
    StartLimitIntervalSec = 0;
  };
};
```

`sshd` is unaffected during the first download; the API only starts once the
model is present.

## 6. llama-server service

Use the NixOS module, overridden for a static user and GPU access:

```nix
services.llama-cpp = {
  enable = true;
  package = pkgs.llama-cpp-rocm; # Qwen4-capable, gfx1200 build
  openFirewall = true;
  settings = {
    host = "0.0.0.0";
    port = 8080;
    model = "/var/lib/llama-cpp/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf";
    n-gpu-layers = 99;
    ctx-size = 32768;
    flash-attn = "on";
    jinja = true;
  };
};

systemd.services.llama-cpp = {
  wants = [ "network-online.target" "llama-model-bootstrap.service" ];
  after = [ "network-online.target" "llama-model-bootstrap.service" ];
  serviceConfig = {
    DynamicUser = lib.mkForce false;
    User = "llama";
    Group = "llama";
    SupplementaryGroups = [ "render" "video" ];
    PrivateUsers = lib.mkForce false; # ROCm + user namespaces can be fragile
    Environment = lib.mkForce [ "HSA_OVERRIDE_GFX_VERSION=12.0.0" ];
  };
};
```

Notes:

- The module's `StateDirectory = "llama-cpp"` already creates
  `/var/lib/llama-cpp`, so the bootstrap and the server share it.
- `mmproj` is omitted (VRAM is tight); it can be added later.
- MTP speculative decoding (`spec-type = "draft-mtp"`) is available in the
  Qwen4-capable build but adds about 0.5 GB VRAM; left off initially.
- If the built binary supports `--reasoning-effort`, add
  `reasoning-effort = "high"`; otherwise clients can set it per request.

## 7. Verification

Before switching:

```bash
git add hosts/InferenceBox modules/server pkgs/qwen4-models overlays/*.nix
nix eval ".#nixosConfigurations.InferenceBox.config.system.build.toplevel" --raw 2>&1 | head -5
nix build ".#nixosConfigurations.InferenceBox.config.system.build.toplevel"
```

Untracked files must be `git add`ed before `nix build`; foreign-host eval catches
eval errors without touching the machine.

After `sudo nixos-rebuild switch --flake .#InferenceBox` on the machine:

```bash
systemctl status llama-model-bootstrap   # download progress in journalctl
journalctl -u llama-cpp -f
curl -s http://localhost:8080/v1/models
rocm-smi --showmeminfo vram
ss -ltn | grep 8080
```

From another LAN machine: SSH as `server` with ace's key, then
`curl http://InferenceBox:8080/v1/models`.

Rollback to the workstation generation:

```bash
sudo nixos-rebuild switch --flake .#AbsoluteCinema
```

## 8. Risks and fallbacks

1. **llama.cpp source bump** — npm dependencies may have changed between v1.1.0
   and the PR merge; pin `npmDepsHash` from the build error. If the unstable
   package layout conflicts with the 26.11 ROCm package set, patch
   `unstable.rocmPackages` instead.
2. **VRAM tightness** — 15.11 GB of 16 GiB. Tuning order: `ctx-size = 16384`,
   then `n-gpu-layers = 36`, then switch the download to IQ3_XXS (same quality
   within noise, 1.1 GB smaller).
3. **ROCm hardening conflicts** — `PrivateUsers` is disabled up front. If the
   server still cannot open `/dev/kfd`, also drop `MemoryDenyWriteExecute` for
   that unit.
4. **Disk space** — 38.4 GB on root. The bootstrap refuses to start with a clear
   message if free space is insufficient.
5. **In-place switch** — desktop services disappear immediately. ace's data
   remains, but SSH is restricted to `server`. Switching back to
   `.#AbsoluteCinema` restores the workstation configuration.

## 9. Files to create / modify

Create:

- `hosts/InferenceBox/default.nix`
- `hosts/InferenceBox/hardware-configuration.nix`
- `modules/server/default.nix`
- `modules/server/boot.nix`
- `modules/server/hardware.nix`
- `modules/server/system.nix`
- `modules/server/network.nix`
- `modules/server/ssh.nix`
- `modules/server/user.nix`
- `modules/server/llama.nix`
- `pkgs/qwen4-models/default.nix`
- `pkgs/qwen4-models/fetch-qwen4-models.sh`
- `overlays/rocm-gfx1200.nix`
- `overlays/llama-qwen4.nix`

Modify:

- `flake.nix` (new `InferenceBox` output)
- `overlays/absolutecinema.nix` (import the extracted ROCm overlay)
- `AGENTS.md` (host table row)

## 10. Implementation verification

Completed on 2026-12-09:

- `nix eval .#nixosConfigurations.InferenceBox.config.system.build.toplevel.drvPath`
  succeeds.
- `nix eval .#nixosConfigurations.AbsoluteCinema.config.system.build.toplevel.drvPath`
  still succeeds after the ROCm overlay extraction.
- `nix build .#nixosConfigurations.InferenceBox.config.services.llama-cpp.package`
  builds the Qwen4-capable llama.cpp with ROCm.
- `nix build .#nixosConfigurations.InferenceBox.config.system.build.toplevel`
  completes.
- The built `llama-server --help` exposes `--ple`, `--reasoning-effort`,
  `--spec-type`, and `--jinja`, confirming the source is past PR #33626.
- The ROCm `rocblas` in the closure contains gfx1200 kernels.
- Generated units validate with `systemd-analyze verify`; `ExecStart` is:
  `llama-server --ctx-size 32768 --flash-attn on --host 0.0.0.0 --jinja
  --model /var/lib/llama-cpp/models/Qwen4-35B-A3B-GSQ-RCO-IQ3_S-00001-of-00002.gguf
  --n-gpu-layers 99 --port 8080`.
- Firewall ports evaluate to `[ 22 8080 ]`; `server` is in
  `llama`, `networkmanager`, `render`, `video`, and `wheel`.
- Both model URLs resolve and report the expected sizes (16,613,949,728 and
  21,760,487,616 bytes).

Not yet done (requires the actual machine):

- `nixos-rebuild switch --flake .#InferenceBox`.
- First model download (~38.4 GB) and a live VRAM/throughput check.

