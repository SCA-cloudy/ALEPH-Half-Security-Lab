#!/bin/bash
# =====================================================================
# 03. Wazuh 서버 (SIEM, 4.9.2 All-in-one) - 192.168.16.102
#     + web-db(192.168.16.90)에 Wazuh agent 설치
# ※ 고정 IP 설정은 00_common_netplan.sh 와 동일 (IP만 192.168.16.102)
# =====================================================================

# ---------- Wazuh 서버 (cloudy@wazuh) ----------
sudo apt update -y && sudo apt upgrade -y
sudo apt install -y iputils-ping vim

sudo curl -sO https://packages.wazuh.com/4.9/wazuh-install.sh && sudo bash ./wazuh-install.sh -a
# -a : 매니저 + 인덱서 + 대시보드를 한 서버에 모두 설치 (All-in-one)
# 29/09/2026 05:39:55 INFO: --- Summary ---
# 29/09/2026 05:39:55 INFO: You can access the web interface https://<wazuh-dashboard-ip>:443
#     User: admin
#     Password: <PASSWORD>        >> Wazuh dashboard Password 해당

sudo systemctl start wazuh-manager
sudo systemctl enable wazuh-manager
sudo systemctl status wazuh-manager

sudo systemctl status wazuh-manager wazuh-indexer wazuh-dashboard
#  >> Active / enabled 확인 끝

# (web) https://192.168.16.102/  (고급 → 접속 시도 → login)
#     User: admin
#     Password: <PASSWORD>

# ---------- Agent : web-db (cloudy@webagent, 192.168.16.90) ----------
sudo wget https://packages.wazuh.com/4.x/apt/pool/main/w/wazuh-agent/wazuh-agent_4.9.2-1_amd64.deb && sudo WAZUH_MANAGER='192.168.16.102' WAZUH_AGENT_NAME='ubuntu-WEBdb-agent' dpkg -i ./wazuh-agent_4.9.2-1_amd64.deb
# WAZUH_MANAGER    : 에이전트가 접속할 매니저 IP
# WAZUH_AGENT_NAME : 대시보드에 표시될 에이전트 이름
sudo systemctl daemon-reload
sudo systemctl start wazuh-agent
sudo systemctl enable wazuh-agent
# Created symlink /etc/systemd/system/multi-user.target.wants/wazuh-agent.service → /usr/lib/systemd/system/wazuh-agent.service.

# 결과 : 대시보드 Endpoints → ubuntu-WEBdb-agent (ID 001, 192.168.16.90, v4.9.2) active

# ---------- 트러블슈팅 : 인덱서 디스크 부족 (cloudy@wazuh) ----------
# 증상 : "Wazuh dashboard server is not ready yet", indexer 로그에 No space left on device
# 원인 : Ubuntu 설치 시 LVM 논리 볼륨이 디스크 일부(24G)만 할당됨
sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv
# -l +100%FREE : 볼륨 그룹의 남은 공간 전부를 추가 / -r : 파일시스템 크기도 함께 확장
# 결과 : 24G → 약 47G, wazuh-indexer / wazuh-dashboard 재시작 후 정상
