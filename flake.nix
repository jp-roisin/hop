{
  description = "hop - ⌘Space launcher for macOS (bookmarks, system commands, file search)";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
    in
    {
      packages.${system}.default = pkgs.swiftPackages.stdenv.mkDerivation {
        pname = "hop";
        version = "0.1.0";
        src = self;
        nativeBuildInputs = [ pkgs.swift ];
        buildPhase = "swiftc -O Sources/hop/main.swift -o hop";
        doCheck = true;
        checkPhase = "./hop --check";
        installPhase = "install -Dm755 hop $out/bin/hop";
      };
    };
}
