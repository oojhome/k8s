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
          name = "configmap-v1.json";
          hash = "sha256-4qI/0kL9tRTHUNW8FEX06AuXsINS+JLIVu4dKjvhfkg=";
        }
        {
          name = "cronjob-batch-v1.json";
          hash = "sha256-6R33I8Fp1a4W4Wmo31zS7YfGnhS1+dnizC6ymqZaJZc=";
        }
        {
          name = "daemonset-apps-v1.json";
          hash = "sha256-S9xNdROdbn1MsgxHRJ9aEp688kjDNLaD94CVUIb595E=";
        }
        {
          name = "deployment-apps-v1.json";
          hash = "sha256-TvJPaKmTSibUFyoHoGb1ni58Jp1GVCU4o4zKE01GnfA=";
        }
        {
          name = "endpoints-v1.json";
          hash = "sha256-++49HGg2pHvqULRFPAVdDCwBiJ3GblA7p3X7degQFpY=";
        }
        {
          name = "endpointslice-discovery-v1.json";
          hash = "sha256-+dq3Kf/evA7dKo9PswAoQuwlKbwLQdKmsdUOTjzzuyU=";
        }
        {
          name = "horizontalpodautoscaler-autoscaling-v1.json";
          hash = "sha256-Fc3bmX0Hpe3riYKbISnyjseyr3rNRVr4SY2DWN7fy28=";
        }
        {
          name = "horizontalpodautoscaler-autoscaling-v2.json";
          hash = "sha256-/ymqm/VGuyLv8hkoJMXwIVi3qrLfKwDUoRVunruX2So=";
        }
        {
          name = "ingress-networking-v1.json";
          hash = "sha256-7G2Ylfdoq5w2g2/+PLBgcA1vJljuDK7G8+ja2u9Jklk=";
        }
        {
          name = "ingressclass-networking-v1.json";
          hash = "sha256-EJakdEC3mMfimWL+PFqM+0QDm1oZMOWkdn+kLljit28=";
        }
        {
          name = "job-batch-v1.json";
          hash = "sha256-A2qAm62aZOViR6VM1XUBLwxfnczOe5komd+0zhO/Eek=";
        }
        {
          name = "limitrange-v1.json";
          hash = "sha256-TNuH3GlcliJfL5hnOgBPvwck0RoQnyCmqhyyLj79i74=";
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
          name = "persistentvolume-v1.json";
          hash = "sha256-Qs+C5vmWYmizcVJD67tYHArwXB9zyLvkQmWjgFrsCNQ=";
        }
        {
          name = "persistentvolumeclaim-v1.json";
          hash = "sha256-saFVPqb8GW8xuWIpaqKDamHuiVFv0uX8qyDfhEct160=";
        }
        {
          name = "pod-v1.json";
          hash = "sha256-d8xInB/dvuyQ+kfJz/9crGRld40cEbPh4cHuFl1yfPc=";
        }
        {
          name = "poddisruptionbudget-policy-v1.json";
          hash = "sha256-EAC3UoL7c2uK5J6Mwm5sUi4cgNHhoMDSnqlfrFWvDoQ=";
        }
        {
          name = "priorityclass-scheduling-v1.json";
          hash = "sha256-YU6IeKyCCZzMwMVekPSHwJztYFeVTLHFGJ9szMV5lFE=";
        }
        {
          name = "replicaset-apps-v1.json";
          hash = "sha256-icFWF6OZ9DacBIJPrOG+df24co/otANI2DAyLxSCLXw=";
        }
        {
          name = "resourcequota-v1.json";
          hash = "sha256-b0BzY/CF6BvrKsWDYHPDvSVcugICd78YDpZiH8XeDu8=";
        }
        {
          name = "role-rbac-v1.json";
          hash = "sha256-CeavMuqCyO08oyImHWfeCndux52hVjWlmeQ+Y6++xK8=";
        }
        {
          name = "rolebinding-rbac-v1.json";
          hash = "sha256-AFvWY9H/33Q0IJ6ggI+RAaU389G7uobH3JfgYpJ7f88=";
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
        {
          name = "statefulset-apps-v1.json";
          hash = "sha256-ghC48i+F2/dfCdtkv53/CixDQvfdCNZy0JQxBRP/6zQ=";
        }
        {
          name = "storageclass-storage-v1.json";
          hash = "sha256-APwEgSK8i3U640vDsKhNJGTuo4ZJiygEMPiFktQMXEc=";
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
          age
          coreutils
          jq
          kubeconform
          yq-go
        ];
        text =
          builtins.replaceStrings
            [ "@SOURCE_ROOT@" "@KUBECONFORM_SCHEMA_LOCATION@" ]
            [ "${source}" "file://${schemas}/{{ .ResourceKind }}{{ .KindSuffix }}.json" ]
            (builtins.readFile ./scripts/validate.sh);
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
          }
          ''
            cp -r --no-preserve=mode,ownership "$source" source
            cd source
            validate
            touch "$out"
          '';

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          age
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
