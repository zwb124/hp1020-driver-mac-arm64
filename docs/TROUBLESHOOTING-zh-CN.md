# HP1020 Printer Application 0.4.3：故障排查

## 一次性收集状态

    sudo launchctl print system/com.zwb124.hp1020-printer-app
    lpstat -t
    lpstat -v
    nc -vz 127.0.0.1 8631
    tail -n 200 /var/log/hp1020-printer-app.log

## 配置工具无法连接 CM428

- 确认填写的是 CM428 当前 IPv4 地址，而不是 Mac 的地址。
- 确认 RAW TCP 端口为 9100（除非打印服务器设置了其他端口）。
- 确认 Mac 与 CM428 网络可达。
- 在终端执行 nc -vz CM428_IP 9100，将 CM428_IP 替换为实际地址。

## 保存配置后没有添加系统打印机

配置工具需要管理员授权。检查：

    sudo launchctl print system/com.zwb124.hp1020-printer-app
    cat "/Library/Application Support/HP1020Printer/network-host.conf"
    lpstat -t

本机 IPP 服务应监听 127.0.0.1:8631。配置 helper 会等待 PAPPL 打印机资源就绪，再通过 lpadmin -m everywhere 创建或更新队列。

## 修改 IP 后仍然无法打印

检查配置文件是否为新地址：

    sudo cat "/Library/Application Support/HP1020Printer/network-host.conf"

新地址会在每次打印任务开始时重新读取。macOS 队列 URI 应仍然是：

    ipp://127.0.0.1:8631/ipp/print

如果服务重启后仍不能工作，收集 launchd 状态、lpstat -t 和服务日志。

## 服务运行但没有实际出纸

HP 1020 需要先发送 Apple ACL 固件，再通过独立 TCP 会话发送 ZjStream 打印数据。确认 CM428 的 RAW TCP 服务可达、打印机开机且 USB 连接正常。IPP 接受任务不代表物理打印已经完成。

## 回滚

0.4.3 尚未通过新的真实硬件测试前，保留 0.3.8 安装包。不要把 0.4.3 的 CI IPP 冒烟测试当成物理打印成功。
