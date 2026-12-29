# HP1020 Printer Application 0.4.0：安装与使用（macOS ARM64）

本文对应安装包：`HP1020-Printer-Application-0.4.0-arm64.pkg`。

## 1. 安装前确认

- 适用于 Apple Silicon（M 系列）Mac。
- 打印机为 HP LaserJet 1020 / 1020 Plus。
- 支持通过网络 RAW TCP/AppSocket 连接，或直接通过 USB 连接到 Mac。
- 0.4.0 不再将打印机 IP 地址写入安装包。
- **不要先卸载旧版 `HP_LaserJet_1020` 队列或旧版 CUPS 驱动。** 新版使用独立的 Printer Application 服务和本地 IPP 队列，旧版保留作回滚。

## 2. 安装

1. 下载并打开 `HP1020-Printer-Application-0.3.8-arm64.pkg`。
2. 按 macOS 安装器提示完成安装。
3. 当前安装包未使用 Developer ID 签名/公证。如果 macOS 阻止打开，请在 Finder 中对安装包使用“右键/按住 Control 点击 → 打开”；若系统仍拦截，按“系统设置 → 隐私与安全性”中的提示允许本次安装。只对从项目官方仓库取得且校验来源可信的安装包执行此操作。
4. 安装脚本会检查程序、PAPPL 动态库和 ACL 固件，注册并启动 launchd 服务，等待本地 IPP 端口就绪，然后自动创建 CUPS 队列 `HP1020_Printer_Application`。
5. 检查服务和队列：

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
lpstat -t
lpstat -v
```

## 3. 默认打印服务器配置

0.3.8 当前 CI 安装包的默认配置为：

- 打印服务器：`10.164.16.91`
- RAW TCP 端口：`9100`
- 本地 IPP 端口：`8631`

如果你的 CM428 地址正是 `10.164.16.91`，通常不需要修改。如果地址不同，先编辑 launchd 配置中的 host 参数：

```sh
sudo /usr/libexec/PlistBuddy -c "Set :ProgramArguments:2 你的CM428地址" \
  /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
```

RAW TCP 端口对应数组中的参数索引 4；如确有需要，可执行：

```sh
sudo /usr/libexec/PlistBuddy -c "Set :ProgramArguments:4 9100" \
  /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
```

修改后重新加载服务：

```sh
sudo launchctl bootout system /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
sudo launchctl bootstrap system /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
sudo launchctl kickstart -k system/com.zwb124.hp1020-printer-app
```

检查配置是否生效：

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
nc -vz 你的CM428地址 9100
```

## 4. 打印验证

新版队列应使用本地 IPP Everywhere 地址：

```text
ipp://127.0.0.1:8631/ipp/print
```

确认队列：

```sh
lpstat -t
lpstat -v
```

从“系统设置 → 打印机与扫描仪”选择 `HP1020_Printer_Application`，打印一份 PDF 测试页。也可以在终端中提交已有 PDF：

```sh
lp -d HP1020_Printer_Application "/完整路径/测试文件.pdf"
```

以纸张实际从 HP LaserJet 1020/1020 Plus 打出为最终成功标准；仅显示“已接受”或队列状态为 idle 不代表物理打印已完成。

## 5. 升级

1. 保留旧版 `HP_LaserJet_1020` 队列和旧版驱动。
2. 安装较新的 ARM64 Printer Application 安装包。
3. 检查 launchd 服务和新版 IPP 队列。
4. 打印 PDF 测试页并确认实际出纸。
5. 确认新版稳定后，再决定是否继续保留旧版。不要在升级过程中手动删除旧版文件或队列。

每个正式发布版本应递增版本号，并提供与版本号一致的安装包文件名和 CI artifact。

## 6. 回滚原则

若新版服务无法启动或无法打印：

- 暂停使用新版队列。
- 不要删除旧版驱动文件。
- 在打印对话框中选择旧版 `HP_LaserJet_1020` 队列继续打印。
- 按故障排查文档收集新版服务状态、CUPS 队列状态和日志。

## 7. 卸载新版（不会卸载旧版）

0.4.0 的安装包没有单独的卸载器。若确实要移除新版，先停止服务并删除**仅新版**的队列：

```sh
sudo launchctl bootout system /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
sudo lpadmin -x HP1020_Printer_Application
```

确认没有再使用新版后，可删除新版专属文件：

```sh
sudo rm -f /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
sudo rm -rf /Library/Printers/HP1020Printer
sudo rm -rf "/Library/Application Support/HP1020Printer"
sudo rm -f /var/log/hp1020-printer-app.log
sudo rm -f /var/log/hp1020-printer-app-install.log
sudo pkgutil --forget com.zwb124.hp1020-printer-app
```

上述步骤只针对新版的 launchd plist、程序目录、状态目录、日志和安装 receipt。**不要删除**旧版的 `/Library/Printers/hp1020`、`/usr/libexec/cups/filter/rastertozjs`、`/usr/libexec/cups/backend/hp1020net`，也不要运行旧版卸载脚本来移除新版。

如果希望保留新版配置/状态以便日后恢复，可在删除前先备份 `/Library/Application Support/HP1020Printer`。

