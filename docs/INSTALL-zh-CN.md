# HP1020 Printer Application 0.3.8：安装与使用（macOS ARM64）

本文对应安装包：`HP1020-Printer-Application-0.3.8-arm64.pkg`。

## 1. 安装前确认

- 适用于 Apple Silicon（M 系列）Mac。
- 打印机为 HP LaserJet 1020 / 1020 Plus。
- 打印机通过网络打印服务器提供 RAW TCP 服务；已验证设备为 UGREEN CM428，地址示例为 `10.164.16.91:9100`。
- **不要先卸载旧版 `HP_LaserJet_1020` 队列或旧版 CUPS 驱动。** 新版使用独立的 Printer Application 服务和本地 IPP 队列，旧版保留作回滚。

## 2. 安装

1. 下载并打开 `HP1020-Printer-Application-0.3.8-arm64.pkg`。
2. 按 macOS 安装器提示完成安装。
3. 当前安装包未使用 Developer ID 签名/公证。如果 macOS 阻止打开，请在 Finder 中对安装包使用“右键/按住 Control 点击 → 打开”；若系统仍拦截，按“系统设置 → 隐私与安全性”中的提示允许本次安装。只对从项目官方仓库取得且校验来源可信的安装包执行此操作。
4. 安装完成后检查后台服务：

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
```

若能显示该服务的 launchd 状态，说明系统已识别服务。还应确认本地 IPP 端点可被 CUPS 查询：

```sh
lpstat -v
```

## 3. 添加 IPP 打印机队列

如果安装过程没有自动创建打印机队列，可通过终端添加：

```sh
sudo lpadmin -p HP1020_Printer_Application -E \
  -v ipp://127.0.0.1:8631/ipp/print -m everywhere
```

也可以打开“系统设置 → 打印机与扫描仪 → 添加打印机”，选择 IP 类型并填写：

- 地址：`127.0.0.1`
- 协议：IPP
- 队列：`/ipp/print`
- 使用：AirPrint / 通用驱动（IPP Everywhere）

队列名称建议使用 `HP1020_Printer_Application`，以便和旧版 `HP_LaserJet_1020` 区分。

## 4. 配置打印服务器地址

Printer Application 通过 RAW TCP 连接打印服务器，默认端口为 9100。请使用该版本安装包提供的配置方式设置 CM428 的实际 IP 和端口；不要把打印机的 USB 地址或 Mac 本机地址填入。

已验证的测试环境为：

- 打印服务器：`10.164.16.91`
- RAW TCP：`9100`
- 打印机：HP LaserJet 1020 Plus

如果你的打印服务器地址不同，应使用自己的实际地址。不要照抄示例 IP。

## 5. 验证与打印

查看服务和队列：

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
lpstat -t
lpstat -v
```

然后从“系统设置 → 打印机与扫描仪”打开新版队列，打印一份 PDF 测试页。也可以在终端中提交已有 PDF：

```sh
lp -d HP1020_Printer_Application "/完整路径/测试文件.pdf"
```

以纸张实际从 HP LaserJet 1020/1020 Plus 打出为最终成功标准；仅显示“已接受”或队列状态为 idle 不代表物理打印已完成。

## 6. 升级

1. 保留旧版 `HP_LaserJet_1020` 队列和旧版驱动。
2. 安装较新的 ARM64 Printer Application 安装包。
3. 检查 launchd 服务和新版 IPP 队列。
4. 打印 PDF 测试页并确认实际出纸。
5. 确认新版稳定后，再决定是否继续保留旧版。不要在升级过程中手动删除旧版文件或队列。

每个正式发布版本应递增版本号，并提供与版本号一致的安装包文件名和 CI artifact。

## 7. 回滚原则

若新版服务无法启动或无法打印：

- 暂停使用新版队列。
- 不要删除旧版驱动文件。
- 在“打印机与扫描仪”中选择旧版 `HP_LaserJet_1020` 队列继续打印。
- 按故障排查文档收集新版服务状态、CUPS 队列状态和日志。

## 8. 卸载说明

0.3.8 的安装包不应被当作旧版驱动的升级覆盖包。新版服务与旧版 CUPS filter/backend 是独立安装的。

安全卸载新版时，先停止新版服务并删除**仅新版**的队列：

```sh
sudo launchctl bootout system/com.zwb124.hp1020-printer-app
sudo lpadmin -x HP1020_Printer_Application
```

如果某条命令提示服务或队列不存在，先用 `launchctl print` / `lpstat -t` 核对当前状态，不要因此删除其他打印组件。

**不要运行旧版的卸载脚本来卸载新版。** 也不要手动删除 `/Library/Printers/hp1020`、`/usr/libexec/cups/filter/rastertozjs` 或 `/usr/libexec/cups/backend/hp1020net`；这些属于旧版驱动或其资源。0.3.8 的完整文件清理/卸载脚本应在核对安装包 receipt 和实际安装清单后单独提供，不能猜测路径后用 `rm -rf` 清理。

