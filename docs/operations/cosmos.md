# Cosmos 首期部署

`s01` 初始化内置 etcd，`s61`、`s62`、`s71`、`s72` 作为 agent，`ws` 作为不参与 etcd 的控制平面。私有 API 为 `https://cos.dnfn.tech:6443`，节点上的名称解析由 `modules/devops/k3s/cluster/cosmos.nix` 管理。

主机在 `modules.nix` 中设置 `modules.devops.k3s.cluster = "cosmos";` 启用 Cosmos，并配置自己的 `role`。首台 server 另外设置 `server.bootstrap = true;`。

## 入网与凭据

1. 在独立管理链路可用时检查各节点的 `tailscale status` 和遗留 K3s 状态。确认可启用 Tailscale 客户端，已有其他控制端登录的主机需先安排隔离。新的 K3s 数据位于 `/var/lib/cosmos/k3s`。
2. 从 `s01` 开始，用同一自建 Headscale 中每台主机各自的一次性预授权密钥入网。先在目标机以 root 权限将密钥写入文件，权限为 `0600`。执行：

    ```sh
    tailscale up --login-server=https://hs.dnfn.tech:24443 \
      --auth-key=file:/run/cosmos-headscale.key \
      --accept-dns=false --accept-routes=false --netfilter-mode=off
    ```

    入网成功后清理临时密钥文件。确认 `s01` 的 `tailscale ip -4` 为 `100.96.0.2`。如分配了其他地址，更新共享配置的 `bootstrapAddress` 后重建节点配置。`ws` 通过 `headscale.acceptRoutes = true` 接收 Cosmos 子网路由，使用 `--accept-routes=true` 入网。

3. 提交 `secrets/data/clusters/cosmos/k3s/` 的密文并更新 secret-hub 的 flake pin。`s01` 用主机钥解密 `bootstrap-ca`、`server-token` 和 `agent-token`，四台 agent 用各自的主机钥解密同一份 `agent-token`。
4. 部署 `s01` 并确认其路由、Headscale 和 K3s API 正常。`cosmos-ca-install.service` 仅在空数据目录原子安装预置 CA，后续沿用已有 TLS 目录。已有数据库却缺少 TLS 目录时，K3s 的启动检查会失败。所有节点通过 `/run/secrets/clusters/cosmos/k3s/` 读取包含预置根 CA 指纹的完整 token。API 就绪后依次接入四台 agent。
5. 新控制节点需要取得 `server-token` 和 `agent-token` 的解密授权。公开根证书保存在同一个 secret-hub pin 的 `public/clusters/cosmos/k3s/root-ca.crt`。根和中间 CA 的签发材料单独加密在 `ca-issuer-backup`，只授权 `ws` 运维钥，供以后轮换 CA 使用。

`ws` 使用 `server.etcd = false`，依赖 `s01` 提供 etcd。通过 Headscale 验证 `ws` 到 `s01` 的 TCP `6443` 和 `2379` 可达。部署前确认锁定的 secret-hub 版本已授权 `ws` 的系统密钥解密两个 token。

CA 包或加入凭据更新后、提交密文前，在能解密这组凭据的环境运行 `bash docs/operations/cosmos-validate-secrets.sh secrets`。该命令检查 CA 文件清单、证书链与私钥配对，以及两个完整 token 的根 CA 指纹。

同一版 Nix 配置、CA 和 token 可以从空目录重建相同的 API 地址与信任链。etcd 和业务数据保留在运行时数据目录，灾备单独执行。使用 `k3s etcd-snapshot save --data-dir /var/lib/cosmos/k3s` 生成快照，并将快照与 `/var/lib/cosmos/k3s/server/token` 一起加密备份到集群外。

## 恢复集群应用

Cosmos 控制节点启动 K3s 前会创建 `/var/lib/cosmos/k3s/server/manifests/coredns.yaml.skip`。s01 的 API 就绪后，先按 [Cosmos CoreDNS 清单](https://github.com/desiyonan/cosmos/tree/main/namespace/kube-system) 恢复集群 DNS，再部署其他应用。CoreDNS 的 Service 和权限也由该清单创建。恢复 etcd 快照时同样使用接管配置。

## 验收

- 节点上的 `getent ahostsv4 cos.dnfn.tech` 应返回 `s01` 的 Headscale IP。在 `s01` 用 `k3s kubectl get --raw='/readyz?verbose'` 检查 API 与 etcd，再用 `k3s kubectl get nodes -o wide` 检查在线节点状态和 Headscale 地址，确认 `ws` 仅有 `control-plane` 角色。
- 在两台 agent 上验证 Pod 间双向连通、Pod DNS 和 `kubectl exec`，同时确认路由、ZeroTier 管理及 3x-ui 入口。记录 Tailscale 直连或中继状态和双向吞吐。
- 从 WAN 检查 TCP `6443`、`2379–2380`、`10250` 和 UDP `8472` 均未开放。Traefik 和 ServiceLB 首期禁用，以保留主机现有公网入口。

## 在 s01 运行指定任务

`s01` 同时运行 kubelet，可承载显式选择的轻量任务。将以下字段放在 Job 或 Deployment 的 `spec.template.spec` 中，并根据任务设置 CPU、内存的 requests 和 limits。

```yaml
nodeSelector:
    cosmos.dnfn.tech/gateway: "true"
tolerations:
    - key: cosmos.dnfn.tech/gateway
      operator: Equal
      value: "true"
      effect: NoSchedule
```

当前 routerd 的转发规则没有覆盖 Kubernetes 的 `cni0` 和 `flannel.1`。首期用无联网依赖的任务验证调度，确认 Pod 落在 `srimsiuh-01` 并成功退出。依赖跨节点 Pod、集群 DNS 或公网的任务先运行在 agent，待 `s01` 的 Pod 转发配置和端到端验证完成后再迁入。

## 在 ws 运行指定任务

`ws` 带有 `cosmos.dnfn.tech/workstation=true:NoSchedule` 污点。能接受工作站随时离线的任务可使用 `cosmos.dnfn.tech/workstation: "true"` 作为节点选择器，并添加与该污点匹配的容忍项。
