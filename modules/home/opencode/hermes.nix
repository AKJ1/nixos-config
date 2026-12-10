{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.hermesAgent;
in
{
  options.hermesAgent = {
    enable = lib.mkEnableOption "Hermes agent, sandboxed with bubblewrap (jailed-agents)";

    package = lib.mkOption {
      type = lib.types.package;
      default = inputs.jailed-agents.lib.${pkgs.system}.makeJailedHermesAgent { };
      defaultText = lib.literalExpression "inputs.jailed-agents.lib.\${pkgs.system}.makeJailedHermesAgent { }";
      description = ''
        The jailed hermes-agent package. Provides `jailed-hermes-agent`, which
        runs the `hermes` CLI inside a bubblewrap sandbox with network access,
        the cwd mounted read-write, and `~/.hermes` read-write. Override to
        adjust the jail, e.g.
        `inputs.jailed-agents.lib.${pkgs.system}.makeJailedHermesAgent { fwdEnv = [ "HERMES_API_KEY" ]; }`.
      '';
    };

  };

  config = lib.mkIf cfg.enable { home.packages = [ cfg.package ]; };
}
