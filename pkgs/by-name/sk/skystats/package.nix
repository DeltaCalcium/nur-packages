{
  lib,
  buildGoModule,
  buildNpmPackage,
  fetchFromGitHub,
  versionCheckHook,
}:

buildGoModule (finalAttrs: {
  pname = "skystats";
  version = "0.1.13";

  src = fetchFromGitHub {
    owner = "tomcarman";
    repo = "skystats";
    tag = "v${finalAttrs.version}";
    hash = "sha256-Hut8jebV8U8EPRFdNsHnFE/txNuCocC68xkga7kSGIg=";
  };

  vendorHash = "sha256-U24ABJLFUrZbvfGAeVTnOfyKHqvgcOm3j/dYwcbcYn0=";

  __structuredAttrs = true;

  # Upstream resolves these relative to the working directory.
  postPatch = ''
    substituteInPlace core/db-migrations.go \
      --replace-fail '"file://../migrations"' "\"file://$out/share/skystats/migrations\""
    substituteInPlace core/core.go \
      --replace-fail '"../docs/logo/' "\"$out/share/skystats/"
    substituteInPlace core/api.go \
      --replace-fail '"../web' '"${finalAttrs.passthru.web}'
  '';

  subPackages = [ "core" ];

  ldflags = [
    "-s"
    "-w"
    "-X main.version=${finalAttrs.version}"
    "-X main.commit=${finalAttrs.src.tag}"
  ];

  postInstall = ''
    mv $out/bin/core $out/bin/skystats
    install -Dm644 docs/logo/skystats_ascii.txt -t $out/share/skystats
    cp -r migrations $out/share/skystats/migrations
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  doInstallCheck = true;

  passthru.web = buildNpmPackage {
    pname = "skystats-web";
    inherit (finalAttrs) version src;

    sourceRoot = "${finalAttrs.src.name}/web";

    npmDepsHash = "sha256-EnGVV9e1AZeGbbKoZkxF+3mxOkRpIZl8mL2dkXTHARY=";

    __structuredAttrs = true;

    installPhase = ''
      runHook preInstall

      cp -r dist $out

      runHook postInstall
    '';

    meta = removeAttrs finalAttrs.meta [ "mainProgram" ];
  };

  meta = {
    description = "Retrieve, store, and display interesting aircraft ADS-B data received via an SDR";
    homepage = "https://github.com/tomcarman/skystats";
    changelog = "https://github.com/tomcarman/skystats/releases/tag/${finalAttrs.src.tag}";
    # Upstream does not specify a license, so all rights are reserved.
    license = lib.licenses.unfree;
    mainProgram = "skystats";
    platforms = lib.platforms.unix;
  };
})
