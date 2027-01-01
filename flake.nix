{
  description = "oojhome Kubernetes manifests";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      source = ./.;
      schemaRev = "d1c4696e4196b30341bd6831f1eaead0585ce936";
      schemaFiles = [
        {
          name = "clusterrole-rbac-v1.json";
          hash = "sha256-P9efvDItiQkL4BagRmMLajmZQVR+f791AWRe43nk/Ms=";
        }
        {
          name = "clusterrolebinding-rbac-v1.json";
          hash = "sha256-P4OiGY/pwXi/dChJ35o/txn+Lzu470Jf7oVZMdrVVM8=";
        }
        {
          name = "deployment-apps-v1.json";
          hash = "sha256-TvJPaKmTSibUFyoHoGb1ni58Jp1GVCU4o4zKE01GnfA=";
        }
        {
          name = "namespace-v1.json";
          hash = "sha256-eXRpbntYMs3PnrY9V9radi/Yo+zjIAuADjUtbb1YuAA=";
        }
        {
          name = "networkpolicy-networking-v1.json";
          hash = "sha256-9jJMxGT2IiiwQY9DjRZyCOT4bH42d7ow9gjnmosmunk=";
        }
        {
          name = "poddisruptionbudget-policy-v1.json";
          hash = "sha256-EAC3UoL7c2uK5J6Mwm5sUi4cgNHhoMDSnqlfrFWvDoQ=";
        }
        {
          name = "resourcequota-v1.json";
          hash = "sha256-b0BzY/CF6BvrKsWDYHPDvSVcugICd78YDpZiH8XeDu8=";
        }
        {
          name = "secret-v1.json";
          hash = "sha256-E3x0pRkvbwJJUeuYeRaw1v7F8CUq02j6EPXiCP3pq5c=";
        }
        {
          name = "service-v1.json";
          hash = "sha256-wD8o+2Fgs4Ast1zDjWUJH53M68Upa/HaKPcbp7p8KIg=";
        }
        {
          name = "serviceaccount-v1.json";
          hash = "sha256-dpoTK/Ei6kJfGdn2WUX4Rq1YuxT/alIXJVA7Az4SfR0=";
        }
      ];
      schemas = pkgs.linkFarm "kubeconform-schemas" (
        map (schema: {
          inherit (schema) name;
          path = pkgs.fetchurl {
            url = "https://raw.githubusercontent.com/yannh/kubernetes-json-schema/${schemaRev}/master-standalone-strict/${schema.name}";
            inherit (schema) hash;
          };
        }) schemaFiles
      );
      validate = pkgs.writeShellApplication {
        name = "validate";
        runtimeInputs = with pkgs; [
          coreutils
          jq
          kubeconform
          yq-go
        ];
        text = builtins.replaceStrings [ "@SOURCE_ROOT@" ] [ "${source}" ] (
          builtins.readFile ./scripts/validate.sh
        );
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

      checks.${system}.validate =
        pkgs.runCommand "validate-check"
          {
            inherit source;
            nativeBuildInputs = [ validate ];
            KUBECONFORM_SCHEMA_LOCATION = "file://${schemas}/{{ .ResourceKind }}{{ .KindSuffix }}.json";
          }
          ''
            cp -r --no-preserve=mode,ownership "$source" source
            cd source
            validate
            touch "$out"
          '';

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
