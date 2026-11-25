# 按 host 启用 modules/ 下可复用模块（options.modules.<name>.enable）
{ lib, ... }:

{
  modules.network.enable = true;
  modules.network.enableIPv6 = true;
  modules.network.networkManager.enable = false;
  modules.network.resolved.enable = false;
  modules.network.proxy.enable = false;

  modules.openssh.enable = true;
  modules.vlan = {
    enable = true;
    tailscale.enable = false;
    zerotier.joinNetworks = lib.mkAfter [ "958563d1c2000001" ];
  };
  modules.graphical.enable = false;
  modules.devops.enable = false;
  modules.devops.k3s = {
    cluster = "cosmos";
    role = "server";
    server.bootstrap = true;
  };
  services.k3s = {
    nodeLabel = [ "cosmos.dnfn.tech/gateway=true" ];
    nodeTaint = [ "cosmos.dnfn.tech/gateway=true:NoSchedule" ];
  };
  modules.develop.enable = false;
}
