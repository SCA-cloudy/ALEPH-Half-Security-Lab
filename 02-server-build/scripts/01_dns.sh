#!/bin/bash
# =====================================================================
# 01. DNS 서버 (bind9) - 192.168.16.155
# 도메인 : cloudy.internal
# ※ 실행 기록 (vim 편집 단계 포함)
# =====================================================================

# --- DNS 설치 ---
sudo apt install -y bind9 bind9-utils dnsutils          # DNS서버, 검사도구, 테스트 도구 설치
sudo systemctl enable --now named
sudo systemctl status named
#      Active: active (running)

# --- 포워더 설정 ---
sudo cp /etc/bind/named.conf.options ~/named.conf.options.bak   # bind9 기본 설정 파일을 홈 폴더에 백업
sudo vim /etc/bind/named.conf.options
#         forwarders {
#                 8.8.8.8;
#                 8.8.4.4;
#         };
#         forward only;
# >> 추가 :set nu 기준 21~25
sudo named-checkconf                                   # 문법 검사 (아무것도 안 나오면 정상)
sudo systemctl restart named
nslookup google.com 192.168.16.155
# Non-authoritative answer:
# Name:   google.com
# Address: 142.250.21.138  ...

# --- 도메인 지정 ---
sudo cp /etc/bind/named.conf.local ~/named.conf.local.bak
sudo cat /etc/bind/named.conf.local

# (관리 PC cmd) 구축 전 확인
#   nslookup cloudy.internal 8.8.8.8
#   *** dns.google이(가) cloudy.internal을(를) 찾을 수 없습니다. Non-existent domain

sudo vim /etc/bind/named.conf.local                    # → configs/named.conf.local
sudo vim /etc/bind/db.cloudy.internal                  # zone 파일 작성 → configs/db.cloudy.internal
sudo cat /etc/bind/db.cloudy.internal

sudo named-checkconf
sudo named-checkzone cloudy.internal /etc/bind/db.cloudy.internal
# zone cloudy.internal/IN: loaded serial 2026093001
# OK

sudo systemctl restart named
sudo systemctl status named
#      Active: active (running) since Wed 2026-09-30 00:41:52 UTC; 9s ago

nslookup web.cloudy.internal 192.168.16.155
# Name:   web.cloudy.internal
# Address: 192.168.16.90
nslookup wazuh.cloudy.internal 192.168.16.155
# Address: 192.168.16.102
nslookup zabbix.cloudy.internal 192.168.16.155
# Address: 192.168.16.163

# (관리 PC cmd) 구축 후 확인
#   C:\Users\Administrator>nslookup web.cloudy.internal 192.168.16.155
#   이름:    web.cloudy.internal
#   Address:  192.168.16.90
#
# (관리 PC) 네트워크 어댑터 DNS를 192.168.16.155로 지정 → 브라우저에서 http://web.cloudy.internal 접속 성공
#           확인 후 PC DNS를 원래 값으로 복구
