{
  lib,
  buildGoModule,
  buildNpmPackage,
  fetchFromGitHub,
}:

let
  version = "0.1.13";

  src = fetchFromGitHub {
    owner = "tomcarman";
    repo = "skystats";
    tag = "v${version}";
    hash = "sha256-Hut8jebV8U8EPRFdNsHnFE/txNuCocC68xkga7kSGIg=";
  };

  web = buildNpmPackage {
    pname = "skystats-web";
    inherit version src;

    sourceRoot = "${src.name}/web";
    npmDepsHash = "sha256-EnGVV9e1AZeGbbKoZkxF+3mxOkRpIZl8mL2dkXTHARY=";

    installPhase = ''
      runHook preInstall
      cp -r dist $out
      runHook postInstall
    '';

    inherit meta;
  };

  meta = {
    description = "Retrieve, store, and display interesting aircraft ADS-B data received via an SDR";
    homepage = "https://github.com/tomcarman/skystats";
    changelog = "https://github.com/tomcarman/skystats/releases/tag/v${version}";
    # Upstream does not specify a license, so all rights are reserved.
    license = lib.licenses.unfree;
    platforms = lib.platforms.unix;
  };
in
buildGoModule {
  pname = "skystats";
  inherit version src;

  vendorHash = "sha256-U24ABJLFUrZbvfGAeVTnOfyKHqvgcOm3j/dYwcbcYn0=";

  subPackages = [ "core" ];

  # Upstream resolves these relative to the working directory.
  postPatch = ''
    substituteInPlace core/db-migrations.go \
      --replace-fail '"file://../migrations"' "\"file://$out/share/skystats/migrations\""
    substituteInPlace core/core.go \
      --replace-fail '"../docs/logo/' "\"$out/share/skystats/"
    substituteInPlace core/api.go \
      --replace-fail '"../web' '"${web}'
  '';

  ldflags = [
    "-s"
    "-w"
    "-X main.version=${version}"
    "-X main.commit=v${version}"
  ];

  postInstall = ''
    mv $out/bin/core $out/bin/skystats
    install -Dm644 docs/logo/skystats_ascii.txt -t $out/share/skystats
    cp -r migrations $out/share/skystats/migrations
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    $out/bin/skystats -version | grep -F "skystats ${version}"
    runHook postInstallCheck
  '';

  passthru = { inherit web; };

  meta = meta // {
    mainProgram = "skystats";
  };
}
