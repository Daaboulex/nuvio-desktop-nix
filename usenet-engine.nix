{
  lib,
  buildGoModule,
  fetchFromGitHub,
}:
buildGoModule (finalAttrs: {
  pname = "nuvio-usenet-engine";
  version = "7aa1cabcf859a259";

  src = fetchFromGitHub {
    owner = "NuvioMedia";
    repo = "nuvio-usenet-engine";
    tag = "usenet-desktop-${finalAttrs.version}";
    hash = "sha256-5dKWKpOIpw5Wc78jsKMEpAQEztTb+yg5S+yWBwEV8s4=";
  };
  vendorHash = "sha256-bRlhflM7pq/1l2RzJRe5/biP9ug7UPPzTRONfc95Q9c=";

  subPackages = [ "cmd/nuvio-usenet" ];

  meta = {
    description = "Usenet streaming engine that Nuvio Desktop starts as a helper";
    homepage = "https://github.com/NuvioMedia/nuvio-usenet-engine";
    license = lib.licenses.gpl3Only;
    mainProgram = "nuvio-usenet";
    platforms = lib.platforms.linux;
  };
})
