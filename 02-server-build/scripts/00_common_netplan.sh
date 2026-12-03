#!/bin/bash
# =====================================================================
# 00. 공통 기본 설정 : 고정 IP (모든 Ubuntu 서버에서 동일하게 실행, IP만 다름)
# 대상 : DNS(.155) / web-db(.90) / Wazuh(.102) / PMM(.106) / OSSEC(.162) / Zabbix(.163) / Snort(.147)
# 아래는 DNS 서버(192.168.16.155)에서 실행한 기록 그대로
# ※ 실행 기록이며 한 번에 돌리는 자동화 스크립트가 아님 (vim 편집 단계 포함)
# =====================================================================

ip -br -c a
# enp0s3  UP  192.168.16.155/24 metric 100   ← DHCP로 받은 주소 (metric 100 = DHCP)

sudo apt update -y && sudo apt upgrade -y
sudo apt install -y iputils-ping vim

ls /etc/netplan
# 50-cloud-init.yaml
ip route
# default via 192.168.16.1 dev enp0s3 proto dhcp src 192.168.16.155 metric 100

sudo cp /etc/netplan/50-cloud-init.yaml ~/netplan-backup.yaml     # 원본 백업
sudo cat /etc/netplan/50-cloud-init.yaml
# network:
#   version: 2
#   ethernets:
#     enp0s3:
#       dhcp4: true

sudo vim /etc/netplan/50-cloud-init.yaml                           # → configs/netplan_50-cloud-init.yaml 내용으로 수정
sudo cat /etc/netplan/50-cloud-init.yaml

sudo chmod 600 /etc/netplan/50-cloud-init.yaml                     # netplan 파일 권한 경고 제거 (root만 읽기/쓰기)
sudo netplan try                                                   # 120초 안에 ENTER 안 누르면 원래 설정으로 자동 복구
# Configuration accepted.

echo "network: {config: disabled}" | sudo tee /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg
# network: {config: disabled}   ← 재부팅 시 cloud-init이 DHCP로 덮어쓰지 않도록 비활성화

sudo netplan apply
ip -br -c a
# enp0s3  UP  192.168.16.155/24   ← metric 100 사라짐 = 고정 IP 적용
ping -c 3 8.8.8.8
# 3 packets transmitted, 3 received, 0% packet loss
