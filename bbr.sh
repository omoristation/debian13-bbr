#!/bin/bash

set -e

echo "==== Debian TCP / ulimit / BBR Optimization Script ===="

# 必须 root
if [ "$(id -u)" != "0" ]; then
   echo "请使用 root 运行"
   exit 1
fi

echo "1. 写入 sysctl 优化参数..."

cat > /etc/sysctl.d/99-bbr.conf <<EOF
# 文件句柄
fs.file-max = 2097152
fs.nr_open = 2097152

# 内存压力下加速丢弃报文，防止 OOM
net.ipv4.tcp_mem = 786432 1048576 1572864

# 缓冲区调整
net.core.rmem_max = 33554432
net.core.wmem_max = 33554432
net.ipv4.tcp_rmem = 4096 87380 33554432
net.ipv4.tcp_wmem = 4096 65536 33554432

# 连接队列与保持
net.core.somaxconn = 65535
net.core.netdev_max_backlog = 65535
net.ipv4.tcp_max_syn_backlog = 65535
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_synack_retries = 2
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_keepalive_time = 600
net.ipv4.tcp_fastopen = 3

# 拥塞控制
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr

# 虚拟内存优化
vm.swappiness = 10
vm.dirty_ratio = 60
vm.dirty_background_ratio = 10
EOF

sysctl --system

echo "2. 配置 limits.conf..."

cat >> /etc/security/limits.conf <<EOF

* soft nofile 1048576
* hard nofile 1048576
* soft nproc 1048576
* hard nproc 1048576
root soft nofile 1048576
root hard nofile 1048576
EOF

echo "3. 配置 systemd 默认限制..."

mkdir -p /etc/systemd/system.conf.d
cat > /etc/systemd/system.conf.d/limits.conf <<EOF
[Manager]
DefaultLimitNOFILE=1048576
DefaultLimitNPROC=1048576
EOF

systemctl daemon-reexec

echo "4. 优化 journald..."

mkdir -p /etc/systemd/journald.conf.d
cat > /etc/systemd/journald.conf.d/limit.conf <<EOF
[Journal]
SystemMaxUse=200M
SystemKeepFree=500M
SystemMaxFileSize=50M
RuntimeMaxUse=100M
MaxRetentionSec=7day
EOF

systemctl restart systemd-journald

echo "5. 确认 BBR 状态..."

modprobe tcp_bbr || true

if lsmod | grep -q bbr; then
    echo "BBR 模块已加载"
else
    echo "BBR 模块未加载，尝试写入 modules-load"
    echo "tcp_bbr" >> /etc/modules-load.d/bbr.conf
fi

echo "当前拥塞算法:"
sysctl net.ipv4.tcp_congestion_control

echo "当前 qdisc:"
sysctl net.core.default_qdisc

echo "6. 当前文件描述符限制:"
ulimit -n

echo "==== 优化完成 ===="
echo "建议重启一次系统确保全部生效"
