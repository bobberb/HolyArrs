{
  description = "Build and test a HolyArrs checkout";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forLinux = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      version = nixpkgs.lib.removeSuffix "\n" (builtins.readFile ./VERSION);
    in
    {
      packages = forLinux (pkgs:
        let
          web = pkgs.buildNpmPackage {
            pname = "holyarrs-web";
            inherit version;
            # The frontend build also reads VERSION and checks words in the backend.
            src = self;
            sourceRoot = "source/app/frontend";
            nodejs = pkgs.nodejs_24;
            npmDepsHash = "sha256-HQg1uyzwvhoZUcbVJSN9O/D29aP6ocS9yB7q4yf5XNw=";
            npmRebuildFlags = [ "--ignore-scripts" ];
            env.HOLYARRS_BUILD_ID = builtins.baseNameOf self.outPath;
            installPhase = ''
              runHook preInstall
              cp -r dist "$out"
              runHook postInstall
            '';
          };
        in
        {
          default = (pkgs.buildGoModule.override { go = pkgs.go_1_27; }) {
            pname = "holyarrs";
            inherit version;
            src = self;
            vendorHash = "sha256-VN+q26F1dmnSBbqvkHFIwehcT7tw7MUXdgUUP2Mju6M=";
            subPackages = [ "app/backend/cmd/holyarrs" ];
            tags = [ "noupdater" ];
            env.CGO_ENABLED = 0;
            ldflags = [ "-s" "-w" "-X main.version=${version}" ];
            preBuild = ''
              mkdir -p app/frontend/dist
              cp -r ${web}/. app/frontend/dist/
            '';
            checkPhase = ''
              runHook preCheck
              go test -tags noupdater -run '^Test(ConfigFile|CheckConfig)' ./app/backend/cmd/holyarrs
              runHook postCheck
            '';
            meta.mainProgram = "holyarrs";
          };
        });

      devShells = forLinux (pkgs: {
        default = pkgs.mkShellNoCC {
          packages = [ pkgs.go_1_27 pkgs.nodejs_24 pkgs.gnumake ];
          CGO_ENABLED = "0";
        };
      });

      checks = forLinux (pkgs: {
        check-config = pkgs.runCommand "holyarrs-check-config" {
          nativeBuildInputs = [ self.packages.${pkgs.stdenv.hostPlatform.system}.default ];
        } ''
          echo 'version: 1' > valid.yaml
          holyarrs check-config -file valid.yaml
          echo 'version: 999' > invalid.yaml
          if holyarrs check-config -file invalid.yaml; then
            echo 'Unexpectedly accepted an unsupported config version' >&2
            exit 1
          fi
          touch "$out"
        '';
      });
    };
}
