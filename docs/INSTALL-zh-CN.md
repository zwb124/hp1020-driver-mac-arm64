# HP1020 Printer Application 0.4.8：安装与使用

## 产品架构

本项目仅提供新版 PAPPL Printer Application，不再包含或支持旧版 CUPS PPD、filter、backend 驱动。安装包不会预设打印机 IP，也不会预先创建物理打印机队列。

## 安装

1. 从 [GitHub Releases](https://github.com/zwb124/hp1020-driver-mac-arm64/releases) 下载最新版 `HP1020-Printer-Application-0.4.8-arm64.pkg`。
2. 安装后打开「应用程序 → HP1020 Printer Utility」。
3. 输入网络打印服务器的 IPv4 地址，RAW TCP 端口通常为 9100。
4. 点击「测试连接」，成功后点击「保存并添加到 macOS」。
5. 在 macOS 管理员授权窗口中确认。
6. 打开「系统设置 → 打印机与扫描仪」，使用 HP LaserJet 1020 Plus 打印。

首次安装不会创建带有固定物理地址的队列；必须先通过 Utility 配置。

## 修改打印服务器地址

在 Utility 中修改地址和端口，重新测试并保存。程序会原子更新 root 所有的配置文件、重启 PAPPL 服务，并确保 macOS 队列继续指向本机 IPP 地址，不需要重新安装或删除队列。

## 工作原理

- macOS 队列：`ipp://127.0.0.1:8631/ipp/print`
- PAPPL 设备 URI：`hp1020://primary`
- 网络目标配置：`/Library/Application Support/HP1020Printer/network-host.conf`
- 后台服务：`com.zwb124.hp1020-printer-app`
- 服务日志：`/var/log/hp1020-printer-app.log`

首次打印会发送 ACL 固件并等待打印机初始化；同一服务进程后续任务复用初始化状态。打印机断电重启或控制器复位后，使用 Utility 中的「重新初始化打印机」。

## 卸载

运行：

```
/Library/Printers/HP1020Printer/uninstall.command
```

- **彻底卸载**：删除 Utility、PAPPL 程序、后台服务、macOS 打印队列、网络配置和运行状态，并清理已知旧版 CUPS 驱动残留。
- **保留配置卸载**：删除程序和服务，但保留当前 PAPPL 网络配置与运行状态。

本项目不再保留旧版 CUPS 驱动作为备用方案。升级安装时会自动删除旧版 HP1020 CUPS 队列、PPD、filter、backend 和项目专属驱动目录，不影响新版 PAPPL 队列及用户配置。

## 系统要求与签名

面向 Apple Silicon，部署目标为 macOS 13 及以上。安装包和 Utility 当前为 ad-hoc 签名，未进行 Developer ID 签名或公证；macOS 可能要求手动允许打开。

新版每次发布均会在 GitHub Releases 提供版本化安装包及 SHA-256 校验文件。
