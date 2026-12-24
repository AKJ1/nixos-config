# Adding a new host

This procedure describes the current, manual host-onboarding workflow. It is
primarily for a graphical `x86_64-linux` host whose user is `ace`. See
[Headless/server hosts](#headlessserver-hosts) before applying it to a server.

Use one exact, case-sensitive host name everywhere. In the examples below:

- `NewHost` is the flake output and `specialArgs.host` value (`<Host>` in paths).
- `desktop-NewHost` is the host directory (`<host-dir>`); the directory name is
  independent of the flake output name.
- `newhost` is the lowercase age/Syncthing identifier (`<hostkey>`).

Run repository commands from the repository root. Replace the example names
before running any command containing them.

> **Do not use `install.sh` unchanged.** It is a legacy installer: its
> `desktop`/`laptop`/`vm` outputs are not registered in the current flake, and it
> does not configure Niri, Syncthing, Home Manager dispatch, or sops/age.

## Host-specific file map

| Purpose | Path or location | Status for a graphical host |
| --- | --- | --- |
| Machine configuration | `hosts/<host-dir>/default.nix` | Required |
| Generated disk/firmware/hardware data | `hosts/<host-dir>/hardware-configuration.nix` | Required |
| Flake registration | `nixosConfigurations.<Host>` in `flake.nix` | Required |
| Private age identity | `/home/ace/.sops-nix/key.txt` on the target | Required for the shared sops setup |
| Public age recipient | `.sops.yaml` | Required for the shared sops setup |
| Encrypted shared secrets | `secrets/ace-secrets.yaml` | Update recipients with `sops updatekeys` |
| Host-specific Home Manager extras | `modules/home/default.<Host>.nix` | Standard setup; otherwise the base fallback is used |
| Home Manager dispatch | `modules/core/user.nix` | Required when using `default.<Host>.nix` |
| Niri configuration | `modules/home/niri/config/<Host>.kdl` | Required |
| Per-host Syncthing module | `modules/home/ace/syncthing/syncthing.<Host>.nix` | Required, but it may be empty |
| Secret declarations | `modules/home/ace/sops.nix` | Only needed for new secrets or a sops-managed Syncthing identity |
| Host overlay | `overlays/<overlay-name>.nix`, then `flake.nix` | Optional |
| Host inventory | `AGENTS.md` | Update the host table |

New `.nix`, `.kdl`, and other referenced files must be staged before a flake
build. The flake reads the Git-tracked source tree, so untracked files can be
invisible to evaluation even though they exist in the working directory.

## 1. Create the machine configuration

Install a minimal NixOS system first and create the `ace` user. For a graphical
host, keep the checkout at:

```text
/home/ace/nixos-config
```

That location is assumed by `modules/core/nh.nix` and by Niri's out-of-store
configuration symlink.

Create `hosts/<host-dir>/` and copy the hardware configuration generated on the
**target machine**:

```bash
mkdir -p hosts/desktop-NewHost
cp /etc/nixos/hardware-configuration.nix \
  hosts/desktop-NewHost/hardware-configuration.nix
```

Alternatively, generate it directly:

```bash
nixos-generate-config --show-hardware-config \
  > hosts/desktop-NewHost/hardware-configuration.nix
```

Review the generated file, especially filesystem UUIDs, EFI/boot entries, swap,
initrd modules, and CPU microcode settings. Do not copy another machine's
`hardware-configuration.nix`: disk UUIDs and hardware modules are not portable.
`InferenceBox` is a deliberate exception because it is another configuration for
the same physical machine as `AbsoluteCinema`.

Create `hosts/desktop-NewHost/default.nix`:

```nix
{ ... }:
{
  imports = [
    ./hardware-configuration.nix
    ./../../modules/core

    # Add only modules needed by this machine, for example:
    # ./../../modules/core/optional/bluetooth.nix
    # ./../../modules/core/optional/docker.nix
    # ./../../modules/core/optional/keyd
  ];

  _module.args.displayConfig = "1.0";
}
```

`displayConfig` is forwarded to Home Manager by `modules/core/user.nix`. Keep it
consistent with the intended display scale, but note that Niri's actual output
scale is set independently in its KDL file.

Importing `modules/core` brings in the complete shared desktop stack, including:

- systemd-boot, EFI variable writes, and the latest kernel;
- NetworkManager, the firewall, and `networking.hostName = host`;
- PipeWire, Steam, Flatpak, virtualization, Niri-related Wayland settings, and
  automatic login;
- the normal user and Home Manager;
- the shared `system.stateVersion` and `home.stateVersion`, both currently
  `25.11`.

Review shared defaults instead of duplicating them in the host file. In
particular, `modules/core/network.nix` supplies the hostname from
`specialArgs.host`; no separate `networking.hostName` is normally needed.

## 2. Register the flake output

Add a block under `outputs.nixosConfigurations` in `flake.nix`:

```nix
NewHost = lib.nixosSystem {
  inherit system;
  modules = [
    {
      nixpkgs.overlays = baseOverlays;
    }
    ./hosts/desktop-NewHost
  ];
  specialArgs = {
    host = "NewHost";
    inherit self inputs username unstable;
  };
};
```

Keep the flake attribute and `host` string identical. That `host` value drives:

- the NixOS hostname;
- Home Manager selection in `modules/core/user.nix`;
- the Niri filename in `modules/home/niri/niri.nix`;
- the Syncthing filename in `modules/home/ace/syncthing/syncthing.nix`.

Pass `unstable` as shown even though a few older host blocks omit it;
`modules/core/user.nix` declares and forwards it.

The flake currently defines one global `system = "x86_64-linux"`. A host with a
different architecture needs a per-host system setting or a small flake refactor;
changing only the host directory is not enough.

No empty per-host overlay is required. If the machine needs one, create
`overlays/newhost.nix` and change the overlay assignment to:

```nix
nixpkgs.overlays = baseOverlays ++ [
  (import ./overlays/newhost.nix)
];
```

`baseOverlays` already includes `overlays/shared.nix`. Reuse a generic overlay
such as `rocm-gfx1200.nix` when appropriate rather than importing another host's
whole overlay; for example, `absolutecinema.nix` also contains a host-specific
Steam workaround.

## 3. Provision sops/age before the first full switch

### Key and secret locations

| Item | Location |
| --- | --- |
| New host's private age identity | `/home/ace/.sops-nix/key.txt` |
| New host's public age recipient | An anchor in `.sops.yaml` |
| Encrypted secret store | `secrets/ace-secrets.yaml` |
| Home Manager sops configuration and declarations | `modules/home/ace/sops.nix` |
| Default decrypted secrets | `/home/ace/.config/sops-nix/secrets/<secret-name>` |
| Decrypted GitHub private/public keys | `/home/ace/.ssh/id_github` and `/home/ace/.ssh/id_github.pub` |

Only the public recipient belongs in Git. The private identity stays on the
target, should have mode `0600`, and should be backed up securely out of band.
Do not print it or copy it into the repository.

This configuration uses a standalone age identity, not the machine's SSH host
keys: `sops.age.sshKeyPaths = [ ];`. Although `ssh-to-age` is installed, no
SSH-key conversion is part of the current workflow.

### Generate the identity on the target

Run these commands on the new machine as `ace`, not as root. If `age-keygen` is
not available yet, first enter `nix-shell -p age`.

```bash
install -d -m 700 "$HOME/.sops-nix"

# Preserve an existing identity; do not regenerate it casually.
if [ ! -e "$HOME/.sops-nix/key.txt" ]; then
  age-keygen -o "$HOME/.sops-nix/key.txt"
fi
chmod 600 "$HOME/.sops-nix/key.txt"

# This is the only value that needs to leave the target.
age-keygen -y "$HOME/.sops-nix/key.txt"
```

`modules/home/ace/sops.nix` also sets `sops.age.generateKey = true`, so Home
Manager activation can create a missing identity. Do not rely on that for
onboarding: generating a key does not authorize it, and activation can still
fail when it tries to decrypt the existing secrets.

### Authorize the public key from an existing host

On a machine whose existing age identity can already decrypt
`secrets/ace-secrets.yaml`, add the target's **public** recipient to both places
in `.sops.yaml`:

```yaml
keys:
  # Keep all existing entries.
  - &newhost age1_REPLACE_WITH_THE_NEW_PUBLIC_RECIPIENT

creation_rules:
  - path_regex: secrets/.*
    key_groups:
      - age:
          # Keep all existing aliases.
          - *newhost
```

Do not remove existing recipients unless intentionally revoking their access.
Adding the YAML anchor alone is insufficient; update the encrypted file's
recipients from the authorized machine:

```bash
SOPS_AGE_KEY_FILE="$HOME/.sops-nix/key.txt" \
  sops updatekeys --yes secrets/ace-secrets.yaml

SOPS_AGE_KEY_FILE="$HOME/.sops-nix/key.txt" \
  sops decrypt secrets/ace-secrets.yaml >/dev/null
```

The explicit `SOPS_AGE_KEY_FILE` matters because this repository does not use
sops' default age-key location. `updatekeys` cannot be run by the new, still
unauthorized identity.

Make the updated `.sops.yaml` and `secrets/ace-secrets.yaml` available in the
target's checkout, then verify on the target without displaying plaintext:

```bash
SOPS_AGE_KEY_FILE="$HOME/.sops-nix/key.txt" \
  sops decrypt secrets/ace-secrets.yaml >/dev/null
```

A successful Nix build does **not** prove that activation can decrypt secrets;
keep this target-side check in the procedure.

If a failed first activation already generated a key, retain that key, derive its
public recipient with `age-keygen -y`, authorize it as above, update the checkout,
and retry. Deleting it would require another recipient update.

### Shared-secret scope and adding secrets

All age recipients in the current creation rule can decrypt the entire shared
store, including API credentials, the GitHub private key, and every Syncthing
private key stored there. Only add a host that should have that level of trust.
Per-host secret isolation would require separate files or creation rules.

The existing declarations in `modules/home/ace/sops.nix` need no change merely
to add a host. Add declarations there only when introducing a new secret or a
new sops-managed Syncthing identity. Edit encrypted values from an authorized
machine with, for example:

```bash
SOPS_AGE_KEY_FILE="$HOME/.sops-nix/key.txt" \
  sops secrets/ace-secrets.yaml
```

Do not put secret values in shell arguments, shell history, Git diffs, or
documentation.

## 4. Add host-specific Home Manager imports

Create `modules/home/default.NewHost.nix`:

```nix
{ ... }:
{
  imports = [
    ./default.nix
    ./vicinae.nix

    # Optional package groups:
    # ./packages/cad
    # ./packages/gaming
    # ./packages/gamedev
    # ./packages/office
    # ./packages/tex
    # ./packages/webdev
  ];
}
```

Then add a branch before the final `else` in `modules/core/user.nix`:

```nix
else if (host == "NewHost") then
  [ ./../home/default.NewHost.nix ]
```

Without a matching branch, Home Manager falls back to `modules/home/default.nix`.
That fallback evaluates the base configuration, but it does not import
`vicinae.nix`; the standard Niri configurations spawn and invoke Vicinae, so the
host-specific file is the recommended desktop setup.

The shared Home Manager configuration imports sops and Syncthing through
`modules/home/ace/default.nix`; they are not opt-in at present. Also note that
the sops age-key path and Syncthing folder paths are hardcoded for `/home/ace`.
A graphical host with a different username needs those assumptions adjusted, not
just a different `username` value in `flake.nix`.

## 5. Add the Niri configuration

Create:

```text
modules/home/niri/config/NewHost.kdl
```

Copy the closest existing configuration as a starting point, then review the
whole file. At minimum, set the target's output connector names, modes, refresh
rates, positions, transforms, and scales. Also review input/touchpad settings,
startup applications, and laptop- versus desktop-specific bindings.

On a running Niri session, inspect the real outputs with:

```bash
niri msg outputs
```

Validate the new file before switching:

```bash
niri validate --config modules/home/niri/config/NewHost.kdl
```

The active Home Manager setting links `~/.config/niri/config.kdl` directly to
`$HOME/nixos-config/modules/home/niri/config/${host}.kdl`. Consequently:

- the filename must match `specialArgs.host` exactly, including case;
- the checkout must remain at `/home/ace/nixos-config` unless the module is
  changed;
- editing the KDL in that checkout immediately changes the configuration seen
  through the symlink, independently of a rebuild.

Two other Home Manager files have literal host conditionals:
`modules/home/ghostty.nix` and `modules/home/kitty.nix` special-case only
`host == "laptop"`. A new laptop with a real hostname does not receive those
settings unless its condition is extended or its host Home module overrides the
settings.

## 6. Add the required Syncthing host module

`modules/home/ace/syncthing/syncthing.nix` unconditionally imports
`./syncthing.${host}.nix`, so every graphical host needs a matching file even
when it has no custom settings.

For a host that lets Syncthing manage its own identity, create an empty module
(the approach used by `xps9340`):

```nix
{ ... }:
{
}
```

Save it as:

```text
modules/home/ace/syncthing/syncthing.NewHost.nix
```

To preserve a Syncthing identity through sops instead, use:

```nix
{ config, ... }:
{
  services.syncthing = {
    key = "${config.sops.secrets.syncthing_key_newhost.path}";
    cert = "${config.sops.secrets.syncthing_cert_newhost.path}";
  };
}
```

For that variant, also:

1. Declare `sops.secrets.syncthing_key_newhost` and
   `sops.secrets.syncthing_cert_newhost` in `modules/home/ace/sops.nix`.
2. Generate or recover the identity with Syncthing's own tooling.
3. Add both values to `secrets/ace-secrets.yaml` through `sops` on an authorized
   host, without printing the private key or placing it on a command line.

If the new machine should participate in shared folders, edit the central
`modules/home/ace/syncthing/syncthing.nix` as well:

- add its Syncthing device ID under `services.syncthing.settings.devices`;
- add the same device name to each desired folder's `devices` list;
- apply the resulting configuration to the peer hosts too.

These device/folder edits are optional for evaluation, but the per-host module
itself is not.

## 7. Review optional hardware and service integration

Choose optional imports in `hosts/<host-dir>/default.nix` deliberately:

| Module | What to review |
| --- | --- |
| `modules/core/optional/bluetooth.nix` | Powers Bluetooth at boot, disables `btusb` autosuspend, and restarts Bluetooth on resume; review power impact on battery hosts |
| `modules/core/optional/printers.nix` | Printing/scanning and scanner-related groups |
| `modules/core/optional/amd.nix` | AMD/ROCm utilities and AMD overdrive support |
| `modules/core/optional/coreultra.nix` | `thermald`, power-profiles-daemon, and related hardware tools |
| `modules/core/optional/docker.nix` | Docker and the user's Docker group |
| `modules/core/optional/ssh.nix` | OpenSSH on port `2222`; password and keyboard-interactive authentication are currently enabled |
| `modules/core/optional/keyd/` | Uses `xps9340.conf` only for literal host `xps9340`, otherwise `base.conf`; add a new config and conditional only if needed |
| `modules/core/optional/ntfs.nix` | udisks2 and wheel mount polkit rules |

Keep kernel parameters, microcode, GPU settings, storage options, and power
configuration in the host file unless they are genuinely shared. Do not copy
another laptop's TLP/PPD, governor, suspend, Bluetooth, or logind settings without
reviewing their battery and thermal effects. Noctalia also has shared idle,
screen-off, lock, and suspend behavior worth reviewing on a laptop.

Other optional integrations:

- Add a client SSH alias to `modules/home/ssh.nix` if other machines should get a
  convenient alias for this host. This is separate from enabling its SSH server.
- Add a host-specific overlay only for a real package or hardware workaround.
- Add a row with the host name, directory, CPU, GPU, and role to the host table in
  `AGENTS.md`.
- For the existing Waypaper defaults, optionally create
  `~/Pictures/wallpapers/others` and populate it from `wallpapers/`; this is user
  data setup, not a host evaluation requirement.

## 8. Stage, validate, and apply

Stage every new file referenced by the flake. For the standard setup, the set is:

```bash
git add flake.nix AGENTS.md .sops.yaml secrets/ace-secrets.yaml \
  hosts/desktop-NewHost \
  modules/core/user.nix \
  modules/home/default.NewHost.nix \
  modules/home/niri/config/NewHost.kdl \
  modules/home/ace/syncthing/syncthing.NewHost.nix
```

Also stage any new overlay, keyd config, or other optional file. Avoid broad
staging when the working tree contains unrelated changes.

Format only the intended Nix files, then run static checks:

```bash
nix run nixpkgs#nixfmt -- \
  flake.nix \
  hosts/desktop-NewHost/default.nix \
  modules/core/user.nix \
  modules/home/default.NewHost.nix \
  modules/home/ace/syncthing/syncthing.NewHost.nix

git diff --check
git diff --cached --check
niri validate --config modules/home/niri/config/NewHost.kdl
```

On the target, repeat the sops preflight before applying the configuration:

```bash
stat -c '%a %n' "$HOME/.sops-nix/key.txt"
SOPS_AGE_KEY_FILE="$HOME/.sops-nix/key.txt" \
  sops decrypt secrets/ace-secrets.yaml >/dev/null
```

Evaluate and build the exact host:

```bash
nix eval ".#nixosConfigurations.NewHost.config.system.build.toplevel" \
  --raw 2>&1 | head -5
nix build ".#nixosConfigurations.NewHost.config.system.build.toplevel"
```

Do not substitute `nix flake check`: it attempts to build every output and is not
a suitable blanket validation for this repository.

After reviewing the build and confirming the target-side checks, the operator can
apply the new configuration on the target:

```bash
sudo nixos-rebuild switch --flake .#NewHost
```

Post-switch checks:

```bash
hostname
readlink -f "$HOME/.config/niri/config.kdl"
stat -c '%a %n' \
  "$HOME/.sops-nix/key.txt" \
  "$HOME/.config/sops-nix/secrets/openrouter_api_key" \
  "$HOME/.config/sops-nix/secrets/opencode_api_key" \
  "$HOME/.ssh/id_github" \
  "$HOME/.ssh/id_github.pub"
systemctl --user status syncthing.service --no-pager
journalctl --user -u sops-nix.service -b --no-pager
```

Expected modes are `600` for the age identity and GitHub private key, `644` for
the GitHub public key, and normally `400` for the default decrypted sops files.
Use `test -s <path>` or decryption to `/dev/null` rather than printing secret
contents.

## Headless/server hosts

`InferenceBox` is a separate pattern: its host file imports `modules/server`, not
`modules/core`. It does not use the graphical Home Manager configuration, Niri
KDL, per-host Syncthing module, or the shared Home Manager age identity. Therefore
the graphical sops/age onboarding above is not required merely to add another
headless host.

A server still needs its own `hosts/<host-dir>/default.nix`, freshly generated
`hardware-configuration.nix`, and `flake.nix` registration. Its `specialArgs` can
override `username`, as `InferenceBox` does with `server`.

Do not import `modules/server` unchanged as a generic server template. It
currently contains InferenceBox-specific networking, SSH access, users, hardware,
and llama.cpp service configuration. Review or split those modules for the new
machine, and add sops/age explicitly if the server actually needs decrypted
secrets.
