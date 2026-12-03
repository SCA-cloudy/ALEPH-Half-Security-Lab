#!/usr/bin/env bash
# ============================================================
# 01_recon.sh  —  정찰 (호스트 식별 + 포트 스캔 + 도메인 등록)
# 대상: Earth.ova (192.168.16.90)  /  공격: Kali (192.168.16.53)
# ============================================================

# [1] 같은 대역에서 대상 호스트 탐색
sudo netdiscover -r 192.168.16.0
#  결과:
#   192.168.16.90   08:00:27:29:16:ea   PCS Systemtechnik GmbH (VirtualBox NIC)

# [2] 전체 포트 + 서비스/버전 스캔
sudo nmap -A -p- 192.168.16.90
#  결과(요약):
#   22/tcp  open  ssh      OpenSSH 8.6
#   80/tcp  open  http     Apache 2.4.51 (Fedora) mod_wsgi Python/3.9  (title: Bad Request 400)
#   443/tcp open  ssl/http Apache 2.4.51 (Fedora)
#   ssl-cert Subject: commonName=earth.local
#   Subject Alternative Name: DNS:earth.local, DNS:terratest.earth.local
#  → 80 포트가 400을 반환 = 서버가 Host 헤더(도메인명)를 기대함
#  → 인증서에서 숨은 도메인 2개 발견: earth.local, terratest.earth.local

# [3] 발견한 도메인을 /etc/hosts 에 등록 (DNS 없이 이름→IP 매핑)
sudo sh -c 'echo "192.168.16.90 earth.local terratest.earth.local" >> /etc/hosts'
