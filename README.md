# nixo-home

## 介绍

我的 `NixOS` 系统配置

```sh
sudo nixos-rebuild switch --flake github:desiyonan/nixos-home
```

```
dotfiles 应用配置文件
hosts    主机硬件配置
lib      工具库
overlays 应用覆盖层
pkgs     自定义应用
services 自定义服务
users    用户账号
```

主机、共享角色、部署凭据和换机状态的归属见 [主机配置目录与维护规范](docs/engineering/host-layout.md)。
