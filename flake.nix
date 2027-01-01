{
  description = "oojhome Kubernetes manifests";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      validate = pkgs.writeShellApplication {
        name = "validate";
        runtimeInputs = with pkgs; [
          coreutils
          jq
          kubeconform
          yq-go
        ];
        text = builtins.readFile ./scripts/validate.sh;
      };
    in
    {
      packages.${system} = {
        inherit validate;
        default = validate;
      };

      apps.${system}.validate = {
        type = "app";
        program = "${validate}/bin/validate";
        meta.description = "Validate Kubernetes manifests";
      };

      checks.${system}.validate = validate;

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          fluxcd
          jq
          kubeconform
          kubectl
          shellcheck
          sops
          yq-go
        ];
      };

      formatter.${system} = pkgs.nixfmt-tree;
    };
}
