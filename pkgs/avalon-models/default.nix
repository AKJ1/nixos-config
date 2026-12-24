{
  writeShellApplication,
  curl,
  coreutils,
}:
writeShellApplication {
  name = "fetch-avalon-models";
  runtimeInputs = [
    curl
    coreutils
  ];
  text = builtins.readFile ./fetch-avalon-models.sh;
}
