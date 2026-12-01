# 主机配置目录与维护规范

这是供后续重构采用的规范草案。当前装配入口为 `flake.nix`、`lib/host.nix` 和 `mesh/hosts/default.nix`。按主机逐步迁移。

仓库负责重建主机系统环境。一次部署应能追溯到主仓库提交、锁文件、目标机器参数以及明确的凭据和状态来源。更换 VPS 时，主机的逻辑身份和软件角色应能直接复用。

## 目标目录

```text
flake.nix / flake.lock
lib/host.nix
modules/                       可复用的 NixOS 功能
pkgs/ / overlays/              软件打包和包集覆盖
mesh/
  hosts/
    default.nix                显式注册和装配主机
    s62/
      default.nix              主机身份、角色装配和少量覆盖
      hardware.nix             架构、磁盘、启动和驱动
      uplink.nix               服务商网卡、地址、网关和 DNS
  profiles/                    VPS、工作站、网关等软件组合
  networks/                    Headscale、EasyTier 等实际网络的成员和拓扑
  users/                       账号、SSH 公钥和个人 Home Manager 配置
secrets/                       secret-hub 加密输入的固定版本
docs/
  engineering/                 目录职责、约定和验证方式
  operations/                  装机、入网、换机及恢复步骤
```

现有生成的 `hardware-configuration.nix` 可以由 `hardware.nix` 导入。需复用的磁盘布局集中维护，各主机由 `hardware.nix` 选择布局并提供目标盘。BIOS 启动盘与 disko 的安装盘应从同一个参数取得。已有主机的 `system.stateVersion` 随该主机的兼容性要求维护。

## 配置归属

| 改动 | 归属 | 示例 |
|---|---|---|
| 具体机器或服务商参数 | 主机的 `hardware.nix` 或 `uplink.nix` | 磁盘、UEFI、驱动、`ens17`、静态 IP、DNS |
| 长期身份及软件角色选择 | 主机的 `default.nix` | Flake 名 `s62`、系统名 `srimsiuh-62`、选择 VPS 和 Cosmos agent profile |
| 多台机器共有的策略 | `mesh/profiles/` | 无头系统默认值、运维账号组合、日志限额、3x-ui 与证书装配 |
| 具体网络的值和成员 | `mesh/networks/` | Headscale 控制端、EasyTier 网段、成员、监听地址和初始 peers |
| 功能实现及生命周期 | `modules/` | 类型化选项、systemd 服务、协议、运行时凭据接口 |
| 用户偏好和终端环境 | `mesh/users/` | 账号及公钥、工作站的桌面软件和 Home Manager |
| 业务工作负载 | 对应业务仓库 | Cosmos 的 Helm、Kubernetes 清单和存储策略 |

### 依赖与命名

- 主机由 `mesh/hosts/default.nix` 通过现有 `lib.mkHost` 统一装配。共享角色与网络在这个入口选择，主机目录内的导入使用同目录文件。通用模块通过现有模块发现入口装载。
- 数据从主机、profile 和具体网络流向通用模块。通用模块用类型化选项接收域名、端口、接口名和凭据路径。服务日志和资源预算属于角色或服务策略。
- 每个共享值由一处声明。EasyTier 的成员和静态地址由同一张表维护。路由器的入站规则读取该服务实际启用的协议、端口和接口。NetworkManager 使用配置指定的完整 TUN 名称。
- 保留稳定的短名、系统名和业务域名。服务商 IP 和网卡名属于接入参数。动态分配的 Headscale 地址由客户端读取，集群角色和允许规则按实际需要决定哪些地址需要固定。
- 可选的网络和服务由装配入口显式选择。共有的默认值用 `mkDefault`，具体主机覆盖放在主机层。桌面用户配置由工作站角色选择，VPS 直接组合所需系统账号。

## 锁定输入、凭据和状态

- 装机和重建使用已提交的主仓库版本及其 `flake.lock`。安装工具使用 Flake 锁定的版本。命令中的 Flake 选择器显式写出目标主机，如 `.#s62`。
- 将 `flake.lock` 的 secret-hub revision 作为构建输入，并与 `secrets/` 子模块指针保持一致。先验证目标提交可由部署环境读取，再更新这两处 pin。
- 启用服务前校验其必要加密输入。密钥和 token 由 SOPS、systemd credentials 或权限受限的文件在运行时交付。部署日志只记录路径、版本和检查结果。
- 对可变状态记录负责服务、存放位置、恢复方式和验收条件。运行时数据库与节点身份走备份或重新注册流程。初始密文版本和最近一次状态备份应可分别追溯。

| 状态 | 恢复方式 |
|---|---|
| 主机 SOPS 解密钥 | 按逻辑主机身份安全交付，换钥时重新授权相关密文 |
| Headscale 控制端 | 恢复数据库、服务密钥和对应版本的策略，再校验已登记节点 |
| Tailscale 客户端 | 默认新注册并接受新地址。确需原身份时，先退役旧进程，再恢复加密备份的客户端状态 |
| K3s agent | 使用该集群的 agent token。空盘复用节点名时，退役旧节点并清理其节点密码记录 |
| 3x-ui、K3s etcd 和业务数据 | 根据服务恢复最新可用快照，再检查运行数据和对外入口 |

## 更换 s62 的 VPS

1. 核对新 VPS 的启动模式、安装盘、网卡、地址、网关和 DNS。在独立管理入口核对目标身份。
2. 当软件角色和平台兼容时，仓库中的换机差异应集中在 `mesh/hosts/s62/hardware.nix`、`uplink.nix` 及必要的部署参数。域名若继续使用原名称，切换其外部 DNS 记录。
3. 使用锁定的安装工具和 `.#s62` 生成目标系统并安装到已核对的盘。交付主机凭据，用短期 Headscale 预授权密钥完成首次登录，入网后清理临时凭据。
4. 完成旧节点退役和同名接替。检查新机 SSH、Headscale 注册、Cosmos Node Ready、跨节点 Pod 网络，以及该主机启用的其他服务。

### 验收记录

| 层级 | 证据 |
|---|---|
| 求值 | 六台主机的配置可求值，启用角色、所需密钥与监听配置匹配 |
| 构建 | 指定提交和锁文件生成可部署的系统闭包 |
| 启动 | 空白盘安装成功，从独立管理链路可进入，目标服务启动 |
| 联网与恢复 | 新机入网并加入集群，业务及数据符合换机验收项 |

## 迁移顺序

1. 以当前提交为基线拆分 `s62`，对照迁移前后的磁盘、路由、角色、端口和 systemd 配置。
2. 将已经验证的 VPS 共有配置推广到 `s61`、`s71` 和 `s72`。保留各主机的网络和服务差异。
3. 将共享网络从主机目录的重复导入移到注册入口，并将既有局部检查汇总到 Flake `checks`。
4. 用一台新 VPS 做从空盘到 `Ready` 的验收，记录实际需要修改的文件与所用的部署输入。

当前入口和已有操作说明可参照 [主机装配](../../lib/host.nix)、[主机清单](../../mesh/hosts/default.nix)、[VPS 运维](../../mesh/hosts/README.md) 和 [Cosmos 组网](../operations/cosmos.md)。
