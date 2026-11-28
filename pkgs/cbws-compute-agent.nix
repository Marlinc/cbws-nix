{
  stdenvNoCC,
  fetchurl,
  binutils,
  lib,
}:
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "cbws-compute-agent";
  version = "0.9.0";

  src = fetchurl {
    url = "http://apt.cbws.cloud/pool/main/c/cbws-compute-agent/cbws-compute-agent_${finalAttrs.version}_amd64.deb";
    hash = "sha256-jq1VvgrcUOYorNsL9UQ/dAdriEEnivC0O+K3ofrwt/w=";
  };

  nativeBuildInputs = [binutils];

  unpackPhase = ''
    runHook preUnpack
    ar x $src
    tar -xzf data.tar.gz
    runHook postUnpack
  '';

  dontPatchELF = true;
  dontStrip = true;

  # The packaged unit hardcodes /usr/bin, so the NixOS module defines its own.
  # Keep the original around to diff against on version bumps.
  installPhase = ''
    runHook preInstall
    install -Dm0755 usr/bin/cbws-compute-agent $out/bin/cbws-compute-agent
    install -Dm0644 usr/lib/systemd/system/cbws-compute-agent.service \
      $out/share/cbws-compute-agent/upstream.service
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    $out/bin/cbws-compute-agent --version
    runHook postInstallCheck
  '';

  meta = {
    description = "Guest agent for CBWS Compute machines";
    homepage = "https://cbws.cloud/";
    # The .deb carries no licence information, so none is claimed here.
    sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    platforms = ["x86_64-linux"];
    mainProgram = "cbws-compute-agent";
  };
})
