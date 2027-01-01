# HP1020 Printer Application 0.4.8：故障排查

## 收集状态

```bash
sudo launchctl print system/com.zwb124.hp1020-printer-app
lpstat -t
lpstat -v
nc -vz 127.0.0.1 8631
tail -n 200 /var/log/hp1020-printer-app.log
```

## Utility 无法连接打印服务器

- 确认输入的是网络打印服务器的 IPv4 地址，而不是 Mac 的地址。
- 确认 RAW TCP 端口通常为 9100。
- 确认打印服务器已开机，且 Mac 可以访问该地址和端口。

## 保存后没有出现 macOS 打印机

配置需要管理员授权。检查后台服务：

```bash
sudo launchctl print system/com.zwb124.hp1020-printer-app
nc -vz 127.0.0.1 8631
lpstat -t
```

本机 IPP 服务应监听 127.0.0.1:8631。Utility 的配置 helper 会重启 PAPPL 服务，并通过 IPP Everywhere 创建或更新 macOS 队列。升级到 0.4.8 时，安装前置脚本还会清理旧版 HP1020 CUPS 队列和文件，不会删除新版 HP1020_Printer 队列。

如果重复保存配置，0.4.8 会先停止已加载的 LaunchDaemon，再重新 bootstrap，避免重复 bootstrap 导致 helper 中断。

## IPP 接受任务但没有实际出纸

HP LaserJet 1020 需要先加载 Apple ACL 固件，再通过独立 RAW TCP 会话发送 ZjStream。检查网络打印服务器、打印机电源和 USB 连接，并保留后台服务日志。IPP 成功只表示本机打印服务接受任务，不等于物理打印已完成。

## 打印机断电重启后无法打印

打开 HP1020 Printer Utility，点击「重新初始化打印机」。服务重启后会自动清除内存中的初始化状态，下一次打印也会重新加载固件。

## 卸载

使用安装包内的：

```
/Library/Printers/HP1020Printer/uninstall.command
```

彻底卸载会删除程序、服务、队列、配置和运行状态，并清理已知旧版 CUPS 驱动残留。保留配置卸载只保留新版 PAPPL 的配置和运行状态。
