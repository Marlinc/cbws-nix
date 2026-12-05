{
  lib,
  stdenvNoCC,
  fetchurl,
  binutils,
  installShellFiles,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "cbws-cli";
  version = "0.93.0";

  # apt.cbws.cloud only listens on port 80; https hangs instead of failing.
  src = fetchurl {
    url = "http://apt.cbws.cloud/pool/main/c/cbws-cli/cbws-cli_${finalAttrs.version}_amd64.deb";
    hash = "sha256-B6IDcCc9b7rjgvrJOcUhcNi4xGP8dN7Vt8LMIiD5R6Y=";
  };

  nativeBuildInputs = [binutils installShellFiles];

  unpackPhase = ''
    runHook preUnpack
    ar x $src
    tar -xzf data.tar.gz
    runHook postUnpack
  '';

  # Static Go binary, nothing to patch.
  dontPatchELF = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm0755 usr/bin/cbws $out/bin/cbws
    ln -s cbws $out/bin/docker-credential-cbws
    install -Dm0644 usr/share/doc/cbws-cli/copyright $out/share/doc/cbws-cli/copyright
    runHook postInstall
  '';

  postInstall = ''
    installShellCompletion --cmd cbws \
      --bash <($out/bin/cbws completion bash) \
      --zsh <($out/bin/cbws completion zsh) \
      --fish <($out/bin/cbws completion fish)
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    $out/bin/cbws --version
    runHook postInstallCheck
  '';

  meta = {
    description = "Command line interface for the CBWS cloud platform";
    homepage = "https://cbws.cloud/";
    license = lib.licenses.asl20;
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    platforms = ["x86_64-linux"];
    mainProgram = "cbws";
  };
})
