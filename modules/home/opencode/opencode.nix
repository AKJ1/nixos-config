{ config, pkgs, ... }:
let
  opencodeConfig = {
    "$schema" = "https://opencode.ai/config.json";
    mcp.nixos = {
      type = "local";
      command = [ "${pkgs.mcp-nixos}/bin/mcp-nixos" ];
      enabled = true;
    };
    mcp.penpot = {
      type = "remote";
      transport.type = "http";
      url = "http://localhost:9001/mcp/stream?userToken=eyJhbGciOiJBMjU2S1ciLCJlbmMiOiJBMjU2R0NNIn0.Ma1VP-LjwWoAx2Lssrf4mNHfE9B5aIG4D2-o7earlm76sCGF438uBw.FtH3vQZBi0VpAzvz.xYam_FzeptwpIem9eJMytmQfOcYMUZ4cFjc2kO_-6T6bM8OIzjp5YUZMZjJD2-OnEsxvSDIR85yIyUSlZplZvP8v7KmabSucDiVGnl7uBrQYjSt0rlD9_xrIljPkuwBxCef6bWGGP6IiUme9fbWy4gb737iRtMWAdbYNQ1S1lgUsz3okMXHd4ISWrZiICNIbx2arGBQ3trnZ.CGUe9QRi5tPHrNpHNxnnAw";
      enabled = true;
    };
    providers = {
      opencode = {
        settings = {
          "baseURL" = "https://opencode.ai/zen/v1";
        };
      };
      opencode-go = {
        settings = {
          apiKey = "{file:${config.sops.secrets.opencode_api_key.path}}";
        };
      };
      inferencebox = {
        name = "InferenceBox (llama.cpp)";
        package = "@opencode/ai/providers/openai-compatible";
        settings.baseURL = "http://192.168.1.140:8080/v1";
        models.avalonqwen = {
          name = "Qwen4 35B-A3B (Avalon)";
          # llama-server alias, identical for the stock and Avalon engines.
          modelID = "qwen4-35b-a3b";
          capabilities = {
            tools = true;
            input = [ "text" ];
            output = [ "text" ];
          };
          compatibility.reasoningField = "reasoning_content";
          limit = {
            context = 131072;
            output = 16384;
          };
        };
        models.qwen = {
          name = "Qwen4 35B-A3B (llama)";
          # llama-server alias, identical for the stock and Avalon engines.
          modelID = "qwen4-35b-a3b";
          capabilities = {
            tools = true;
            input = [ "text" ];
            output = [ "text" ];
          };
          compatibility.reasoningField = "reasoning_content";
          limit = {
            context = 131072;
            output = 16384;
          };
        };

      };
    };
  };
in
{
  home.packages = with pkgs; [
    opencode
    mcp-nixos
  ];

  xdg.configFile."opencode/opencode.json" = {
    text = builtins.toJSON opencodeConfig;
  };
}
