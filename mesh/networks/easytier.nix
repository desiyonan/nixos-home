# 全节点共享 EasyTier 平行组网（与 Headscale 完全独立）
{ config, lib, ... }:

let
  port = 11010;
  networkName = "dnfn-mesh";
  nodes = {
    srimsiuh-01 = {
      alias = "s01";
      ip = "10.144.144.1";
      endpoint = "s01.dnfn.tech";
    };
    ws = {
      alias = "ws";
      ip = "10.144.144.7";
      endpoint = null;
    };
    srimsiuh-51 = {
      alias = "s51";
      ip = "10.144.144.51";
      endpoint = "s51.dnfn.tech";
    };
    srimsiuh-61 = {
      alias = "s61";
      ip = "10.144.144.61";
      endpoint = "s61.dnfn.tech";
    };
    srimsiuh-62 = {
      alias = "s62";
      ip = "10.144.144.62";
      endpoint = "s62.dnfn.tech";
    };
    srimsiuh-71 = {
      alias = "s71";
      ip = "10.144.144.71";
      endpoint = "s71.dnfn.tech";
    };
    srimsiuh-72 = {
      alias = "s72";
      ip = "10.144.144.72";
      endpoint = "s72.dnfn.tech";
    };
  };

  hostName = config.networking.hostName;
  knownHost = builtins.hasAttr hostName nodes;
  me = nodes.${hostName} or null;
  isPublic = knownHost && me.endpoint != null;

  peerNodes = lib.filterAttrs (name: node: name != hostName && node.endpoint != null) nodes;
  peerUris = lib.mapAttrsToList (_: node: "tcp://${node.endpoint}:${toString port}") peerNodes;

  hostAliases = lib.mapAttrs' (
    name: node:
    lib.nameValuePair node.ip (
      lib.unique [
        "${node.alias}.et"
        "${name}.et"
      ]
    )
  ) nodes;
in
{
  assertions = [
    {
      assertion = knownHost;
      message = "mesh/networks/easytier.nix: host '${hostName}' is not registered in the EasyTier node table.";
    }
  ];

  modules.easytier = lib.mkIf knownHost {
    enable = lib.mkDefault true;
    inherit networkName port;
    ipv4 = "${me.ip}/24";
    listen = isPublic;
    # NAT/办公网客户端（ws）禁用 UDP 打洞，强制走 TCP 避开出向 UDP 限速。
    disableUdpHolePunching = !isPublic;
    peers = peerUris;
    hosts = hostAliases;
  };
}
