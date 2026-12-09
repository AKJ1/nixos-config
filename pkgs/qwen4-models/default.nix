{
  writeShellApplication,
  curl,
  coreutils,
}:
writeShellApplication {
  name = "fetch-qwen4-models";
  runtimeInputs = [
    curl
    coreutils
  ];
  text = builtins.readFile ./fetch-qwen4-models.sh;
}
