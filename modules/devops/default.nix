{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.modules.devops;

  devopsEnable =
    description:
    lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = description;
    };
in
{
  options.modules.devops = {
    enable = lib.mkEnableOption "DevOps tooling (containers, Kubernetes, cloud CLIs, etc.)";

    aliyun.enable = devopsEnable "Alibaba Cloud CLI";
    cloudflare.enable = lib.mkEnableOption "Cloudflare CLI";
    gcloud.enable = devopsEnable "Google Cloud CLI";
    aws.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "AWS CLI and SAM CLI";
    };

    containerd.enable = devopsEnable "containerd runtime and nerdctl";
    kubectl.enable = devopsEnable "kubectl";
    k9s.enable = devopsEnable "k9s Kubernetes TUI";
    etcd.enable = devopsEnable "etcd client";
    helm.enable = devopsEnable "Helm";
    virtualbox.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "VirtualBox host support";
    };
    k8s.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Kubernetes CLI tools (kubectl ecosystem extras)";
    };
    waydroid.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Waydroid + waydroid-helper GUI";
    };
    rancher.enable = devopsEnable "Rancher CLI";
  };

  config.environment.systemPackages = lib.optionals (cfg.enable && cfg.cloudflare.enable) [
    pkgs.unstable.cf
  ];

  imports = lib.listModules ./.;
}
