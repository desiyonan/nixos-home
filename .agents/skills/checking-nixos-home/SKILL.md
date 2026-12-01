---
name: checking-nixos-home
description: Use when reviewing or changing nixos-home host layout, formatting first-party configuration, preparing a VPS replacement, or verifying a reproducible NixOS deployment.
---

# 检查 nixos-home

先读 [主机维护规范](../../../docs/engineering/host-layout.md)，确认当前工作树、基线提交和用户要求的验证层级。

1. 用 `git status --short` 区分现有工作和本次改动。清理空目录用 `rmdir`，保留 Git 元数据和子模块。用 `git check-ignore --no-index` 分别验证应忽略的生成物及应保留的源码、锁文件、密文和软件资源。
2. 主机入口和 `services/default.nix` 优先用 `lib.listModules ./.` 自动发现本层模块。核对每个发现的子目录都提供 `default.nix`，测试、数据及由其他模块导入的文件在发现范围外或有明确的排除和归属。硬件配置需要分文件时，用 `hardware/default.nix` 作为唯一硬件入口，将磁盘布局等依赖放在 `hardware/`，由该入口导入。可替换硬件和上联参数由主机提供。各主机从 `mesh.networks` 和 `mesh.profiles` 显式选择共享模块，主机清单负责注册和附加通用用户配置。新增文件后让 Git 能识别它，再从 Flake 运行检查。
3. 先用 `nix develop .#maintenance -c bash scripts/repo-format.sh --write` 格式化，再用同一命令的 `--check` 模式复核。检查 `git diff --check`。脚本只读取根仓库的 Git 文件清单，跳过 `secrets/` 子模块。工具和文件覆盖范围见仓库规范。
4. 批量迁移前固定实际工作树的 Flake 源码并记录各主机的 `system.build.toplevel.drvPath`。从当前生效的导入出发迁移，保留停用模块的状态。移动目录后检查脚本和独立检查的相对路径。逐台对比系统 derivation 与引导、磁盘、网络、服务、密文引用和入站策略。有差异时追踪来源，复跑受影响的已有检查，并分别记录求值、构建和运行结果。
5. 使用一次性虚拟盘和隔离网络验证 VPS 接替。用合成的上联参数验证旧配置、切换后的地址与路由以及恢复结果。对于 s62，运行 `nix build --no-link --no-write-lock-file -L .#checks.x86_64-linux.s62-vps-switch`，核对旧上联启动、切换取得 DHCP、SSH 握手、重启持久化和回退。VM 始终使用测试凭据与测试服务，正式凭据和集群连接留在现网。
6. 报告验证的层级和观察到的结果。先确认测试确实执行了切换，再据此报告。实机安装、现网 Headscale 注册和 Cosmos Ready 各记录自己的验收证据。
