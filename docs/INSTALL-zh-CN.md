# HP1020 Printer Application 0.4.0：安装与使用（macOS ARM64）

对应安装包：`HP1020-Printer-Application-0.4.0-arm64.pkg`。

## 1. 版本与适用范围

- Apple Silicon（M 系列）Mac。
- HP LaserJet 1020 / 1020 Plus。
- 网络连接：RAW TCP / AppSocket，用户自行填写 IP 地址或主机名，默认端口 9100。
- 本地连接：USB，PAPPL 使用随安装包提供的 libusb 运行库发现和访问设备。
- 0.3.8 是已经在真实 HP 1020 Plus + UGREEN CM428 环境中验证成功的稳定版本；0.4.0 是新增网络配置和 USB 支持的测试版本。不要删除 0.3.8 的备份文件或回滚能力。

## 2. 安装

1. 下载并打开 `HP1020-Printer-Application-0.4.0-arm64.pkg`。
2. 按 macOS 安装器提示完成安装。
3. 安装包未使用 Developer ID 签名/公证。如果 macOS 阻止打开，请确认安装包来自项目仓库，再按系统提示允许本次安装。
4. 安装程序会部署 ARM64 应用、PAPPL、libusb、HP 1020 ACL 固件和 launchd 服务。
5. 检查服务：

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
```

## 3. 添加打印机

打开本机管理页面：

```text
http://127.0.0.1:8631/addprinter
```

点击 **Add Printer**。应用不再把任何打印机 IP 地址写死在安装包中；此版本配置一台 HP 1020 系列打印机，可在网络和 USB 连接方式之间选择。

### 网络打印机

1. 选择 **Network Printer**。
2. 输入打印服务器的 IP 地址或主机名。
3. 使用 RAW / AppSocket 连接，默认端口为 `9100`。
4. 选择 HP LaserJet 1020 驱动并完成添加。

例如，打印服务器地址为 `192.168.1.100` 时，填写这个地址即可，不需要修改安装包或 LaunchDaemon。

### USB 本地打印机

1. 将 HP LaserJet 1020 / 1020 Plus 直接连接到 Mac 的 USB 接口。
2. 在 **Add Printer** 页面选择检测到的 USB 打印机。
3. 核对设备型号后添加。

USB 发现和数据传输使用 PAPPL/libusb。USB 路径已经加入 0.4.0，但仍需在实际 HP 1020 USB 设备上完成首次物理打印验证；如果列表中没有设备，先检查 USB 线缆、转接器以及打印机是否以 USB Printer Class 方式暴露接口。

## 4. 创建 macOS 打印队列

从 0.3.8 升级时，安装程序会保留已有的 `HP1020_Printer_Application` CUPS 队列。先在上面的管理页面添加打印机，随后检查：

```sh
lpstat -p -d
lpstat -v
```

如果是全新安装，或者系统中没有这个队列，在 PAPPL 页面成功添加第一台打印机后执行：

```sh
sudo /Library/Printers/HP1020Printer/bin/configure-cups-queue
```

这会创建本机 IPP Everywhere 队列 `HP1020_Printer_Application`，指向：

```text
ipp://127.0.0.1:8631/ipp/print
```

## 5. 打印验证

在“系统设置 → 打印机与扫描仪”中选择 `HP1020_Printer_Application`，打印 PDF 测试页。也可以执行：

```sh
lp -d HP1020_Printer_Application "/完整路径/测试文件.pdf"
```

以纸张实际从打印机输出为成功标准；仅显示“已接受”或队列状态为 idle 不代表物理打印完成。

日志位置：

- 应用日志：`/var/log/hp1020-printer-app.log`
- 安装日志：`/var/log/hp1020-printer-app-install.log`
- LaunchDaemon：`/Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist`

## 6. 升级和回滚

0.4.0 不会主动删除旧版 CUPS PPD/filter/backend 文件。建议先验证网络连接，再验证 USB 连接；如果新版出现问题，保留旧版 `HP_LaserJet_1020` 队列作为回滚方案。

0.3.8 稳定版和 0.4.0 测试版是不同版本。确认 0.4.0 在你的连接方式上实机打印成功后，再决定是否清理旧版。

## 7. 卸载 0.4.0（不会卸载旧版驱动）

```sh
sudo launchctl bootout system /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
sudo lpadmin -x HP1020_Printer_Application 2>/dev/null || true
sudo rm -rf /Library/Printers/HP1020Printer
sudo rm -f /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
sudo rm -rf "/Library/Application Support/HP1020Printer"
```

以上仅移除新版 Printer Application。不要误删旧版驱动或 macOS/HP 其他打印组件。
