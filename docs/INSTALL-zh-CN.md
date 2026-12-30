# HP1020 Printer Application 0.4.2：安装与使用（macOS ARM64）

对应测试安装包：`HP1020-Printer-Application-0.4.2-arm64.pkg`。

> 0.4.2 是取消网页配置后的开发测试版。0.3.8 已在真实 HP LaserJet 1020 Plus + UGREEN CM428 环境中通过物理打印测试。0.4.2 使用统一正式目录、后台服务和 8631 端口。安装前会自动清理此前 HP1020 项目的 PAPPL 版本、传统 CUPS 驱动、队列、服务、配置和日志；不保留旧版回退环境。

## 1. 安装

1. 下载并打开 `HP1020-Printer-Application-0.4.2-arm64.pkg`。
2. 按 macOS 安装器提示完成安装。
3. 安装包目前未使用 Developer ID 签名/公证。如果系统拦截，请先确认安装包来自项目仓库，再按 macOS 的安全提示允许安装。
4. 安装程序会部署 ARM64 Printer Application、PAPPL 运行库、USB 运行库、HP 1020 ACL 固件和 launchd 后台服务。
5. 检查后台服务：

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app
```

**不需要打开浏览器，不需要访问任何网页。** 后台服务只在本机 `127.0.0.1:8631` 提供 IPP 打印接口。

## 2. 在 macOS 系统设置中添加打印机

1. 打开 **系统设置 → 打印机与扫描仪**。
2. 点击 **添加打印机、扫描仪或传真机**（加号）。
3. 选择顶部的 **IP** 标签页。
4. 按以下信息填写：

| 项目 | 填写内容 |
|---|---|
| 地址 | `127.0.0.1:8631` |
| 协议 | **IPP** |
| 队列 | `ipp/print` |
| 名称 | HP LaserJet 1020 |
| 使用 | 选择 macOS 提供的 **AirPrint / 驱动程序**选项 |

5. 点击添加，之后在打印对话框中选择刚添加的 HP LaserJet 1020。

如果 macOS 的 IPP 选项没有自动识别，请先检查后台服务是否运行，以及端口是否监听：

```sh
nc -vz 127.0.0.1 8632
```

注意：这个 IPP 地址是本机后台应用的地址，不是 CM428 的物理地址。macOS 把打印任务交给本机应用，再由应用转发给 HP 1020。

## 3. 网络打印服务器配置

当前安装包默认使用之前测试过的 CM428 RAW TCP 地址 `10.164.16.91:9100`。如果你的打印服务器地址发生变化，执行：

```sh
sudo /Library/Printers/HP1020Printer/bin/configure-network-printer 10.164.16.91 9100
```

把命令中的 IP 换成实际打印服务器 IP 即可。端口默认是 9100，可以省略：

```sh
sudo /Library/Printers/HP1020Printer/bin/configure-network-printer 192.168.1.100
```

脚本会更新配置并重启后台服务，不需要重新安装，也不需要网页配置。

## 4. 切换为 USB 直连

如果希望 HP 1020 直接通过 USB 连接 Mac：

1. 先把 USB 线连接到 Mac。
2. 执行：

```sh
sudo /Library/Printers/HP1020Printer/bin/configure-network-printer usb
```

3. 后台服务会清除网络目标配置，并在启动时通过 PAPPL/libusb 搜索 HP LaserJet 1020 USB 设备。
4. 回到系统设置，添加本机 IPP 打印机（如果此前已添加，无需重复添加）。

当前设计是**网络配置优先**：只要 `network-host.conf` 存在，就使用网络打印服务器；删除该配置后才尝试 USB 自动发现。

## 5. 打印验证

建议先打印一页 PDF 测试页，再打印多页文档。只有纸张实际输出才算通过；队列显示已接受或空闲并不等于物理打印成功。

检查日志：

- 应用日志：`/var/log/hp1020-printer-app.log`
- 安装日志：`/var/log/hp1020-printer-app-install.log`
- LaunchDaemon：`/Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist`

## 6. 升级与回滚

0.4.2 是清洁替换安装：安装器会清除旧版应用、旧版队列以及传统 CUPS PPD/filter/backend。请确认不再需要旧版后再安装。

## 7. 完整卸载

安装包内置完整清理脚本，重新安装 0.4.2 时会自动执行。若要单独清理，可在项目源码目录运行 `sudo bash packaging/uninstall-all.sh`（若该脚本随项目源码提供）。

```sh
sudo launchctl bootout system /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
sudo rm -rf /Library/Printers/HP1020Printer
sudo rm -f /Library/LaunchDaemons/com.zwb124.hp1020-printer-app.plist
sudo rm -rf "/Library/Application Support/HP1020Printer"
```

以上命令只移除新版 Printer Application。不要误删旧版驱动或其他 HP 打印组件。
