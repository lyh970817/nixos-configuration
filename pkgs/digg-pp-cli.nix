{
  lib,
  fetchFromGitHub,
  buildGoModule,
  go_1_26,
}:

let
  buildGo126Module = buildGoModule.override { go = go_1_26; };
in
buildGo126Module rec {
  pname = "digg-pp-cli";
  version = "2026.12.2";

  src = fetchFromGitHub {
    owner = "mvanhorn";
    repo = "printing-press-library";
    rev = "e8cc18b0de384a41b6cd6cff3966cb641cad1ad6";
    hash = "sha256-qRw/GUQLPLoGgeWVdbS3HHvDEmN0TVd+6A+ESlRO7b4=";
  };

  modRoot = "library/media-and-entertainment/digg";
  subPackages = [ "cmd/digg-pp-cli" ];

  vendorHash = "sha256-7ZLAqsXD0YuWeBo7z0Alf7GD87LQltaXTuPm1SrMhlo=";

  meta = with lib; {
    description = "Read-only CLI for Digg AI story leaderboards, GitHub feeds, and pipeline events";
    homepage = "https://printingpress.dev";
    license = licenses.mit;
    platforms = platforms.linux;
    mainProgram = "digg-pp-cli";
  };
}
