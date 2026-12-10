# merman-cli 0.12.3 (Apache-2.0), a headless Mermaid renderer in Rust. Not in nixpkgs on 2026-12-10.
{ lib, rustPlatform, fetchFromGitHub }:
rustPlatform.buildRustPackage rec {
  pname = "merman-cli";
  version = "0.12.3";
  src = fetchFromGitHub {
    owner = "Latias94";
    repo = "merman";
    rev = "v${version}";
    hash = "sha256-3dvKiarock6w+42uIRIpCRXwkefRQZTKT0Pco8NA8IY=";
  };
  cargoLock.lockFile = "${src}/Cargo.lock";
  cargoBuildFlags = [ "-p" "merman-cli" ];
  doCheck = false;  # the workspace tests need fixtures and fonts; the trial ran the binary on 12 diagrams instead
  meta = {
    description = "Headless Mermaid renderer: SVG, PNG, PDF without a browser";
    homepage = "https://github.com/Latias94/merman";
    license = lib.licenses.asl20;
    mainProgram = "merman-cli";
  };
}
