# HP1020 Printer Application 0.4.2：故障排查

先区分三个环节：launchd 服务是否运行、本地 IPP 队列是否连接、打印任务是否真正送到打印机。不要只凭 CUPS 显示“已接受”判断物理打印成功。

## 1. 一次性收集状态

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app-0.4.2
lpstat -t
lpstat -v
```

重点检查：

- launchd 是否显示服务已加载、进程是否持续运行。
- 新版队列是否指向 `ipp://127.0.0.1:8632/ipp/print`。
- 队列是否 accepting requests，任务是否卡在 processing。
- 旧版 `HP_LaserJet_1020` 队列是否仍存在（它应保持独立）。

## 2. 服务没有运行

先查看 launchd 详细状态：

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app-0.4.2
```

若服务未加载，检查安装包是否完整安装，以及系统是否因未签名/未公证而阻止执行。不要直接复制 dylib 或从其他版本覆盖程序文件；应使用同一版本的完整安装包重新安装。

如果服务已加载但进程退出，收集近期系统日志：

```sh
log show --last 15m --style compact \
  --predicate 'process == "hp1020-printer-app"'
```

把完整错误（尤其是 `dyld`、`Library not loaded`、`code signature`）保留下来。

## 3. 服务运行，但 IPP 队列不可用

确认队列 URI：

```sh
lpstat -v
```

0.4.2 测试队列应指向：

```text
ipp://127.0.0.1:8632/ipp/print
```

确认本机服务端口是否监听：

```sh
nc -vz 127.0.0.1 8632
```

如果端口没有监听，优先排查 Printer Application 服务，而不是重装或删除旧版 CUPS 驱动。

## 4. 查看应用日志

新版服务将标准输出和错误输出写入：

```text
/var/log/hp1020-printer-app-0.4.2.log
```

安装和后台服务启动阶段的日志为：

```text
/var/log/hp1020-printer-app-0.4.2-install.log
```

查看最近日志：

```sh
tail -n 200 /var/log/hp1020-printer-app-0.4.2.log
tail -n 100 /var/log/hp1020-printer-app-0.4.2-install.log
```

打印服务器地址和端口保存在：

```text
/Library/Application Support/HP1020Printer-0.4.2/network-host.conf
```

默认 RAW TCP 目标为构建时写入的 `10.164.16.91:9100`。如需修改，请使用安装说明中的 `configure-network-printer` 命令；不需要编辑 plist。

## 5. IPP 接受任务，但打印机没有出纸

这表示问题可能发生在 IPP job callback、栅格转换、固件传输或 RAW TCP 设备连接阶段。逐项确认：

1. CM428 的 IP 地址是否正确。
2. CM428 的 RAW TCP 9100 端口是否可达：

   ```sh
   nc -vz 10.164.16.91 9100
   ```

   将示例地址替换为自己的打印服务器地址。
3. 打印机是否已开机、无卡纸，CM428 与打印机 USB 连接是否正常。
4. 收集 Printer Application 的系统日志，以及 `lpstat -t` 输出。

HP LaserJet 1020 系列需要加载 ACL 固件。项目使用 Apple HP 1020 ACL 固件，不应拿 HPLIP 的 `.fw` 文件替代。新版应用负责在独立 RAW TCP 会话中发送固件，再发送 ZjStream 打印数据；若日志显示固件文件缺失或传输失败，应保留原始错误信息，不要手工替换固件。

## 6. 重启新版服务

只有在确认新版服务卡死或停止响应时才重启：

```sh
sudo launchctl kickstart -k system/com.zwb124.hp1020-printer-app-0.4.2
```

随后再次检查：

```sh
sudo launchctl print system/com.zwb124.hp1020-printer-app-0.4.2
lpstat -t
```

重启服务不会要求卸载旧版驱动，也不应删除旧版队列。

## 7. 临时回到旧版

如果新版持续无法打印：

1. 在打印对话框中选择旧版 `HP_LaserJet_1020` 队列。
2. 用旧版队列打印测试页。
3. 保留新版安装文件和日志用于定位问题。

不要删除 `/usr/libexec/cups/filter/rastertozjs`、`/usr/libexec/cups/backend/hp1020net`、`/Library/Printers/hp1020` 等旧版组件。

## 8. 提交问题时请附上

- macOS 版本和芯片架构。
- `sudo launchctl print system/com.zwb124.hp1020-printer-app-0.4.2` 输出。
- `lpstat -t` 和 `lpstat -v` 输出。
- 上述 `log show` 命令中与失败任务对应的完整错误。
- CM428 的实际 IP、RAW 端口，以及打印机是否实际出纸。

提交日志前请遮盖公网 IP、用户名或其他不希望公开的信息。
