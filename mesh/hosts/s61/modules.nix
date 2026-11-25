# s61 host 模块开关（网络/SSH 见 configuration.nix）
{ ... }:

{
  modules.network.enable = true;
  modules.network.enableIPv6 = true;
  modules.network.networkManager.enable = false;
  modules.network.resolved.enable = true;
  modules.network.proxy.enable = true;
  # mihomo 等共享配置：secrets/data/programs/
  secret-hub.extraSecrets = [ "programs" ];

  modules.openssh.enable = true;
  modules.headscale.enable = true;
  modules.vlan.enable = false;

  modules.graphical.enable = false;
  modules.devops.enable = false;
  modules.devops.k3s = {
    cluster = "cosmos";
    role = "agent";
  };
  modules.develop.enable = false;
}
