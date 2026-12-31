# HP1020 Printer Application 0.4.3：安装与使用

## 设计原则

安装包不包含任何打印机 IP 地址，也不会预先创建打印机队列。打印机地址由用户在安装完成后通过原生 macOS 配置工具填写。更换 CM428 地址时不需要重新安装。

## 安装

1. 安装 HP1020-Printer-Application-0.4.3-arm64.pkg。
2. 打开「应用程序 → HP1020 Printer Utility」。
3. 输入 CM428 的 IPv4 地址，端口通常为 9100。
4. 点击「测试连接」。
5. 测试成功后点击「保存并添加到 macOS」。
6. 在 macOS 管理员授权窗口中确认。
7. 完成后，在「系统设置 → 打印机与扫描仪」中可以看到 HP LaserJet 1020 Plus。

首次安装时，系统不会出现预先写死地址的打印机队列；必须先完成配置工具中的添加操作。

## 修改打印机 IP

例如 CM428 从 10.164.16.91 改为 192.168.1.100：

1. 打开 HP1020 Printer Utility。
2. 修改 IP 地址。
3. 点击「测试连接」。
4. 点击「保存并添加到 macOS」并授权。

工具会更新受保护的配置文件、重启打印服务，并确认 macOS 队列仍然指向本机 IPP 服务。原有 macOS 队列名称和本地 IPP 地址保持不变，不需要删除队列或重新安装。

## 工作原理

- macOS 队列固定连接 ipp://127.0.0.1:8631/ipp/print。
- PAPPL 内部设备标识固定为 hp1020://primary。
- 实际 CM428 地址保存在 /Library/Application Support/HP1020Printer/network-host.conf。
- 每次打印任务开始发送时，打印应用重新读取当前目标地址。
- 地址配置由 root 权限 helper 原子更新；普通用户不能直接修改系统配置文件。

## 故障诊断

    sudo launchctl print system/com.zwb124.hp1020-printer-app
    lpstat -t
    nc -vz 127.0.0.1 8631
    tail -n 200 /var/log/hp1020-printer-app.log

如果连接测试失败，先检查 CM428 IP、RAW TCP 9100 端口、电源及网络。若配置成功但没有实际出纸，保留服务日志和 lpstat -t 输出。

## 兼容性与状态

此版本以 macOS 13 及以上为应用部署目标，并针对 Apple Silicon 构建。当前工程包为 ad-hoc 签名，尚未进行 Developer ID 公证。未来 macOS 兼容性需要逐版本验证。

0.4.3 在完成 CI 和真实打印测试前属于工程测试版本。0.3.8 仍是此前已由用户通过 CM428 实际出纸验证的版本。
