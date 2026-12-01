# 主机配置目录与维护规范

本规范用于现有主机的逐步迁移，以及新主机的装配与验收。当前装配入口为 `flake.nix`、`lib/host.nix` 和 `mesh/hosts/default.nix`。

仓库负责重建主机系统环境。一次部署应能追溯到主仓库提交、锁文件、目标机器参数以及明确的凭据和状态来源。更换 VPS 时，主机的逻辑身份和软件角色应能直接复用。

## 目标目录

```text
flake.nix / flake.lock
lib/host.nix
modules/                       可复用的 NixOS 功能
pkgs/ / overlays/              软件打包和包集覆盖
mesh/
  hosts/
    default.nix                注册主机，附加通用用户配置
    s62/
      default.nix              主机入口和稳定身份
      hardware/
        default.nix            硬件入口，装配启动和驱动
        disko.nix              磁盘与分区布局
      uplink.nix               服务商网卡、地址、网关和 DNS
      modules.nix              该主机的软件选项与少量覆盖
      services/               有独立职责的本机服务配置
        default.nix            自动发现同层服务模块
  profiles/                    主机按需选用的软件组合和 BBR 等策略
  networks/                    Headscale、EasyTier 等实际网络的成员和拓扑
  users/                       账号、SSH 公钥和个人 Home Manager 配置
secrets/                       secret-hub 加密输入的固定版本
docs/
  engineering/                 目录职责、约定和验证方式
  operations/                  装机、入网、换机及恢复步骤
```

## 单台主机目录

`default.nix` 是每台主机的唯一入口。上联参数放在 `uplink.nix`。软件选项和本机服务文件按实际内容建立，主机入口优先使用 `lib.listModules ./.` 发现本机模块。

| 文件                                                   | 建立条件                               | 内容和边界                                                                                                                                                                                          |
| ------------------------------------------------------ | -------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `default.nix`                                          | 每台主机                               | 声明 `networking.hostName`、`system.stateVersion`，导入本目录的配置。短名 `s62` 由上一级主机清单注册，系统名 `srimsiuh-62` 在这里定义。现有主机迁移时沿用其 `system.stateVersion`。                 |
| `hardware.nix` 或 `hardware/default.nix`               | 主机有具体的启动、磁盘、驱动或平台要求 | 声明架构、BIOS 或 UEFI、启动盘、固件、内核模块、文件系统、交换分区及硬件相关参数。由这里选择 disko 布局，BIOS 模板用同一个盘参数配置 disko 和 GRUB。                                                |
| `hardware/hardware-configuration.nix`                  | 保留生成器探测结果时                   | 存放设备探测产生的配置，由 `hardware/default.nix` 导入。人工维护的启动策略和硬件调整留在硬件入口。若采用 disko，分区和挂载声明以所选布局为准。                                                      |
| `hardware/disko.nix`                                   | 主机需要独有磁盘布局时                 | 定义该机器的分区、文件系统和挂载点，由 `hardware/default.nix` 引入。共有布局由多台主机选用同一模板。                                                                                                |
| `uplink.nix`                                           | 主机需要指定接入网卡或上联方式时       | 配置物理网卡匹配、DHCP 或静态地址、默认路由、上联 DNS，以及服务商要求的 VLAN、MTU 或链路参数。Headscale 和 EasyTier 的成员、地址分配与 peer 配置由共享网络层维护。                                  |
| `modules.nix`                                          | 角色默认值之外还有本机软件选项时       | 设置功能开关、所需软件和少量本机覆盖。例如 `ws` 的工作站专属选择或 K3s 节点污点。共有日志策略、账号组合和无头服务默认值由相应 profile 提供。                                                        |
| `services/<name>.nix` 或 `services/<name>/default.nix` | 存在需要独立维护的本机服务时           | 配置该服务在本机的域名、监听、访问规则、证书、运行依赖和凭据引用。只有一个 Nix 文件时用文件形式，需要脚本或检查时用子目录。可复用的服务实现放在根目录的 `modules/`，共享组合放在 `mesh/profiles/`。 |

### 本机模块发现

- `lib.listModules` 发现同一层的普通 `.nix` 文件和子目录，跳过当前入口 `default.nix`。发现的子目录需要提供自己的 `default.nix`。例如 `services/default.nix` 也使用 `lib.listModules ./.` 加载本层服务。
- 测试表达式、数据和由其他模块负责导入的文件需要置于发现范围之外，或在对应入口显式排除并说明归属。
- 迁移已有主机时先核对实际发现的条目和现有导入图，再对比生效的配置。新增模块文件需要进入 Git 的 Flake 源码范围。

### 硬件模块装配

- 每台主机只保留一个硬件入口。硬件配置集中在一个文件时用 `hardware.nix`。有磁盘布局或生成的探测配置等子文件时用 `hardware/default.nix`。
- 主机入口用 `lib.listModules ./.` 发现 `hardware/`。把 `disko.nix` 等硬件子文件放在 `hardware/`，由硬件入口显式导入，主机根目录保留可独立加载的模块。
- 采用 disko 的硬件入口同时导入 disko 的 NixOS 模块和所选磁盘布局。使用 BIOS 和 GRUB 时，引导设备从同一份磁盘定义读取。
- 隔离 VM 导入与主机相同的硬件入口，并由测试提供虚拟盘和隔离网络。只调整硬件目录结构时，对比迁移前后的磁盘设备、分区和引导配置，构建目标主机并复跑现有 VM 检查。

`s62` 是目录装配的参考实现。 [主机入口](../../mesh/hosts/s62/default.nix) · [硬件入口](../../mesh/hosts/s62/hardware/default.nix) · [磁盘布局](../../mesh/hosts/s62/hardware/disko.nix) · [VM 检查](../../checks/s62-vps-switch.nix)

### 迁移现有文件

| 现有位置                                                     | 迁移后的归属                                                                                                                                              |
| ------------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `configuration.nix`                                          | 主机名和 `system.stateVersion` 归 `default.nix`，启动与硬件归硬件入口，具体上联归 `uplink.nix`，软件选择归 profile 或本机 `modules.nix`。                 |
| `memory.nix`                                                 | 上联网卡、静态地址或 DHCP 归 `uplink.nix`，日志配额和通用 VPS 服务策略归 VPS profile，单机资源差异归 `modules.nix` 或相应服务。文件内容迁完后移除该入口。 |
| 本机的 `3x-ui.nix`、`headscale.nix`、`router-managed.nix` 等 | 本机特有的服务装配归 `services/`，多台机器共有的选项归相应 profile。服务防火墙规则跟随服务配置，路由器 LAN 和 DHCP 策略跟随路由服务。                     |

先按内容迁移，再决定文件是否保留。例如 `s62` 的 `ens17` 和静态网关归 `uplink.nix`，`s61`、`s71`、`s72` 的 DHCP 网卡匹配也归同一层。`ws` 的磁盘和休眠设备归硬件层，Orca 的 Tailscale 入站端口归本机服务配置。`s01` 的网卡固件归硬件层，Headscale HTTPS 和路由管理归各自服务配置。 [s62 上联](../../mesh/hosts/s62/uplink.nix) · [s62 硬件](../../mesh/hosts/s62/hardware/default.nix) · [VPS 基础配置](../../mesh/profiles/vps-base.nix) · [ws 硬件](../../mesh/hosts/ws/hardware/default.nix) · [s01 装配入口](../../mesh/hosts/s01/default.nix)

## 配置归属

| 改动                   | 归属                             | 示例                                                                     |
| ---------------------- | -------------------------------- | ------------------------------------------------------------------------ |
| 具体机器或服务商参数   | 主机的硬件入口或 `uplink.nix`    | 磁盘、UEFI、驱动、`ens17`、静态 IP、DNS                                  |
| 长期身份及软件角色选择 | 主机清单和该主机的 `default.nix` | 主机入口定义 `srimsiuh-62` 并选择 VPS profile，主机选项设定 Cosmos agent |
| 多台机器共有的策略     | `mesh/profiles/`                 | 无头系统默认值、运维账号组合、日志限额、3x-ui 与证书装配                 |
| 具体网络的值和成员     | `mesh/networks/`                 | Headscale 控制端、EasyTier 网段、成员、监听地址和初始 peers              |
| 功能实现及生命周期     | `modules/`                       | 类型化选项、systemd 服务、协议、运行时凭据接口                           |
| 用户偏好和终端环境     | `mesh/users/`                    | 账号及公钥、工作站的桌面软件和 Home Manager                              |
| 业务工作负载           | 对应业务仓库                     | Cosmos 的 Helm、Kubernetes 清单和存储策略                                |

### 依赖与命名

- 主机由 `mesh/hosts/default.nix` 通过现有 `lib.mkHost` 统一装配。主机清单负责注册和附加通用用户配置。主机入口的模块发现以本机目录为边界。通用模块通过现有模块发现入口装载。
- 数据从主机、profile 和具体网络流向通用模块。通用模块用类型化选项接收域名、端口、接口名和凭据路径。服务日志和资源预算属于角色或服务策略。
- 每个共享值由一处声明。EasyTier 的成员和静态地址由同一张表维护。路由器的入站规则读取该服务实际启用的协议、端口和接口。NetworkManager 使用配置指定的完整 TUN 名称。
- 保留稳定的短名、系统名和业务域名。服务商 IP 和网卡名属于接入参数。动态分配的 Headscale 地址由客户端读取，集群角色和允许规则按实际需要决定哪些地址需要固定。
- 可选的共享网络、profile 和服务由各主机显式选择。共有的默认值用 `mkDefault`，具体主机覆盖放在主机层。桌面用户配置由工作站角色选择，VPS 直接组合所需系统账号。

### 选用共享网络与 profile

`mesh` 沿用 `dotfs` 的命名导出方式。`mesh/networks/default.nix` 和 `mesh/profiles/default.nix` 按名称导出可用于 `imports` 的模块路径。主机入口接收装配时传入的 `mesh`，把所需条目和本机模块一起导入。下面是 `s62` 的选择。

```nix
{ lib, mesh, ... }:
{
  imports = lib.listModules ./. ++ [
    mesh.networks.easytier
    mesh.profiles.vps-base
    mesh.profiles.bbr
  ];
}
```

`imports` 在包集求值前解析，所以使用主机入口接收的 `mesh`。点文件仍可通过 `pkgs.mesh.dotfs` 供模块配置读取。BBR 由 `mesh.profiles.bbr` 单独提供，主机按需选用。

## 锁定输入、凭据和状态

- 装机和重建使用已提交的主仓库版本及其 `flake.lock`。安装工具使用 Flake 锁定的版本。命令中的 Flake 选择器显式写出目标主机，如 `.#s62`。
- 将 `flake.lock` 的 secret-hub revision 作为构建输入，并与 `secrets/` 子模块指针保持一致。先验证目标提交可由部署环境读取，再更新这两处 pin。
- 启用服务前校验其必要加密输入。密钥和 token 由 SOPS、systemd credentials 或权限受限的文件在运行时交付。部署日志只记录路径、版本和检查结果。
- 对可变状态记录负责服务、存放位置、恢复方式和验收条件。运行时数据库与节点身份走备份或重新注册流程。初始密文版本和最近一次状态备份应可分别追溯。

| 状态                       | 恢复方式                                                                       |
| -------------------------- | ------------------------------------------------------------------------------ |
| 主机 SOPS 解密钥           | 按逻辑主机身份安全交付，换钥时重新授权相关密文                                 |
| Headscale 控制端           | 恢复数据库、服务密钥和对应版本的策略，再校验已登记节点                         |
| Tailscale 客户端           | 默认新注册并接受新地址。确需原身份时，先退役旧进程，再恢复加密备份的客户端状态 |
| K3s agent                  | 使用该集群的 agent token。空盘复用节点名时，退役旧节点并清理其节点密码记录     |
| 3x-ui、K3s etcd 和业务数据 | 根据服务恢复最新可用快照，再检查运行数据和对外入口                             |

## 更换 s62 的 VPS

1. 核对新 VPS 的启动模式、安装盘、网卡、地址、网关和 DNS。在独立管理入口核对目标身份。
2. 当软件角色和平台兼容时，仓库中的换机差异应集中在 `mesh/hosts/s62/hardware/`、`uplink.nix` 及必要的部署参数。域名若继续使用原名称，切换其外部 DNS 记录。
3. 使用锁定的安装工具和 `.#s62` 生成目标系统并安装到已核对的盘。交付主机凭据，用短期 Headscale 预授权密钥完成首次登录，入网后清理临时凭据。
4. 完成旧节点退役和同名接替。检查新机 SSH、Headscale 注册、Cosmos Node Ready、跨节点 Pod 网络，以及该主机启用的其他服务。

### 验收记录

| 层级       | 证据                                                   |
| ---------- | ------------------------------------------------------ |
| 求值       | 六台主机的配置可求值，启用角色、所需密钥与监听配置匹配 |
| 构建       | 指定提交和锁文件生成可部署的系统闭包                   |
| 启动       | 空白盘安装成功，从独立管理链路可进入，目标服务启动     |
| 联网与恢复 | 新机入网并加入集群，业务及数据符合换机验收项           |

## 迁移与验收

1. 从实际待迁移的工作树固定 Flake 源码和锁定输入。工作树已有改动时，以该工作树的有效配置为对照，记录每台主机的 `config.system.build.toplevel.drvPath`。
2. 先列出当前生效的导入，再整理入口、硬件、上联和本机服务。保留主机标识、共享模块选择及已有启用状态。停用的旧模块和独立检查放在自动发现范围之外，移动含脚本或检查的目录时核对其相对路径。
3. VPS 通过 `mesh.profiles.vps-base` 选择可复用的无头配置。本机上联参数由 `uplink.nix` 提供，原有日志配额和其他主机差异在本机覆盖。BBR 继续由实际使用它的主机独立选用。网关的 WAN、LAN 和 DHCP 策略随路由服务维护，工作站的应用和桌面服务各自装配。
4. 列出迁移后的实际发现结果。逐台核对引导、磁盘、网络、服务、凭据引用和策略，比较迁移前后的系统 derivation。有差异时追踪变动的依赖和有效配置，确认差异来源。复跑受影响的已有检查，分别记录求值、构建和运行结果。

以下命令固定当前 Flake 源码并记录目标主机的系统 derivation。完成迁移后从当前工作树求同一属性。

```sh
source_before="$(nix flake metadata --offline --no-write-lock-file --json . | jq -er .path)"
nix eval --offline --no-write-lock-file --raw \
  "path:$source_before#nixosConfigurations.s62.config.system.build.toplevel.drvPath"
```

当前入口和已有操作说明可参照 [主机装配](../../lib/host.nix)、[主机清单](../../mesh/hosts/default.nix)、[VPS 运维](../../mesh/hosts/README.md) 和 [Cosmos 组网](../operations/cosmos.md)。

## 仓库检查与格式

维护用的开发环境由 [devshells/default.nix](../../devshells/default.nix) 按平台定义，使用锁定的 Nixpkgs 提供格式化工具。格式范围为 Git 已跟踪及本次准备新增的一方 Nix、Python、shell、Rust、Markdown、YAML、JSON 和 TOML。脚本以根仓库的 Git 文件清单为输入，跳过 `secrets/` 子模块。磁盘映像、补丁、生成的锁文件和程序专用数据保留各自的格式。

```sh
nix develop .#maintenance -c bash scripts/repo-format.sh --write
nix develop .#maintenance -c bash scripts/repo-format.sh --check
git diff --check
```

全仓格式化和结构迁移分别检查。主机代码迁移时保留迁移前的主机参数、系统角色和服务启动配置作为对照。共享配置修改按受影响主机核对，主机专属修改同时检查其他主机的同类配置。

Flake 检查由 [checks/default.nix](../../checks/default.nix) 按平台注册，每个检查在独立文件中定义。`flake.nix` 导出整个检查集合。

## s62 切换的 VM 检查

```sh
nix build --no-link --no-write-lock-file -L .#checks.x86_64-linux.s62-vps-switch
```

测试载入 s62 的硬件和静态上联模块及 VPS 基础配置。两台 VM 用独立虚拟盘和两条隔离的虚拟网连接。测试覆盖旧上联启动、换虚拟网卡后取得 DHCP 地址、默认路由和 SSH 握手、重启保留新配置与测试数据，以及恢复旧配置后再次启动。测试使用合成地址。实际供应商装机、Headscale 节点注册和 Cosmos Ready 按换机流程独立验收。
