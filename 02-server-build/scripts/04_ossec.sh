#!/bin/bash
# =====================================================================
# 04. OSSEC 서버 (HIDS 4.1.0) - 192.168.16.162
#     + DNS(192.168.16.155)에 OSSEC agent 설치
# ※ 고정 IP 설정은 00_common_netplan.sh 와 동일 (IP만 192.168.16.162)
# ※ 에이전트 인증 키는 <OSSEC_AGENT_KEY> 로 가림
# =====================================================================

# ---------- OSSEC 서버 (cloudy@ossec) ----------
sudo apt update -y
sudo apt install -y build-essential make zlib1g-dev libpcre2-dev libevent-dev libssl-dev libz-dev libsqlite3-dev
# c 컴파일러 / 빌드 도구 / 빌드 순서 자동진행용 도구 / 압축, 암호화 등 라이브러리 설치

wget -q -O - https://updates.atomicorp.com/installers/atomic | sudo bash    # Atomicorp 저장소 추가
# Do you agree to these terms? yes                                          # 라이선스 동의

sudo apt update -y
sudo apt install -y ossec-hids-server                  # OSSEC 서버 패키지 설치
sudo ls /var/ossec
# active-response  agentless  bin  contrib  etc  logs  queue  rules  stats  tmp  var

sudo cp /var/ossec/etc/ossec.conf ~/ossec.conf.bak     # 백업 파일 복사
sudo vim /var/ossec/etc/ossec.conf                      # → configs/ossec_server.conf.excerpt
sudo grep -n "email_notification" /var/ossec/etc/ossec.conf
# 5:    <email_notification>no</email_notification>
sudo grep -n -A 3 "<remote>" /var/ossec/etc/ossec.conf
# 116:  <remote>
# 117-    <connection>secure</connection>
# 118-    <allowed-ips>192.168.16.0/24</allowed-ips>
# 119-  </remote>

# --- 에이전트 등록 + 키 발급 ---
sudo /var/ossec/bin/manage_agents
#   (A)dd an agent (A).                ← 에이전트 추가
#   (E)xtract key for an agent (E).    ← 키 꺼내기
#   (L)ist already added agents (L).   ← 목록 보기
#   (R)emove an agent (R).             ← 삭제
#   (Q)uit.                            ← 종료
#
# 1) Agent 추가 : dns
#   Choose your action: A,E,L,R or Q: a
#    * A name for the new agent: dns
#    * The IP Address of the new agent: 192.168.16.155
#    * An ID for the new agent[001]:
#   Confirm adding it?(y/n): y
#
# 2) 키 꺼내기
#   Choose your action: A,E,L,R or Q: e
#   Provide the ID of the agent to extract the key (or '\q' to quit): 001
#   Agent key information for '001' is:
#   <OSSEC_AGENT_KEY>
#
# 3) 나가기
#   Choose your action: A,E,L,R or Q: q

sudo /var/ossec/bin/manage_agents -l                    # Agent 추가 된지 확인
# Available agents:
#    ID: 001, Name: dns, IP: 192.168.16.155

# ---------- DNS 서버에서 진행 (cloudy@dns) ----------
# 에이전트: 준비 패키지 + Atomicorp + 에이전트 설치 → ossec.conf에 서버 IP 입력 → manage_agents로 키 가져오기
sudo apt update -y
sudo apt install -y build-essential make zlib1g-dev libpcre2-dev libevent-dev libssl-dev libz-dev libsqlite3-dev
# >> OSSEC agent가 사용하는 라이브러리 설치
wget -q -O - https://updates.atomicorp.com/installers/atomic | sudo bash
# Do you agree to these terms? (yes/no) [Default: yes] yes   >> DNS 서버에 Atomicorp 저장소 추가

sudo apt update -y
sudo apt install -y ossec-hids-agent                   # OSSEC 에이전트 패키지 설치
sudo ls /var/ossec
# active-response  agentless  bin  etc  logs  queue  tmp  var

sudo cp /var/ossec/etc/ossec.conf ~/ossec-agent.conf.bak   # 백업용 파일 복사
sudo vim /var/ossec/etc/ossec.conf                     # 서버 ip 등록 → configs/ossec_agent.conf.excerpt
sudo head /var/ossec/etc/ossec.conf
#   <client>
#     <server-ip>192.168.16.162</server-ip>
#   </client>

sudo /var/ossec/bin/manage_agents                      # Agent에 키 입력하기
#   Choose your action: I or Q: i
#   Paste it here (or '\q' to quit): <OSSEC_AGENT_KEY>
#   Agent information:  ID:001  Name:dns  IP Address:192.168.16.155
#   Confirm adding it?(y/n): y
#   Added.
#   Choose your action: I or Q: q

# ---------- OSSEC 서버 시작 (cloudy@ossec) ----------
sudo /var/ossec/bin/ossec-control start
sudo /var/ossec/bin/ossec-control status

# ---------- DNS 에이전트 시작 (cloudy@dns) ----------
sudo /var/ossec/bin/ossec-control restart
# Completed.
sudo /var/ossec/bin/ossec-control status
# ossec-logcollector is running...
# ossec-syscheckd is running...
# ossec-agentd is running...
# ossec-execd is running...

# ---------- 연결 확인 (cloudy@ossec) ----------
sudo /var/ossec/bin/agent_control -l                   # 서버에 연결된 agent 상태 조회 및 목록 출력
#    ID: 000, Name: ossec (server), IP: 127.0.0.1, Active/Local
#    ID: 001, Name: dns, IP: 192.168.16.155, Active

# ---------- 탐지 테스트 ----------
# (cloudy@dns) OSSEC가 읽을 /var/log/auth.log 생성을 위해 rsyslog 설치 (minimized 이미지라 없음)
sudo apt install -y rsyslog
sudo systemctl enable --now rsyslog
ls -l /var/log/auth.log
# -rw-r----- 1 syslog adm 460 Sep 30 07:40 /var/log/auth.log
sudo /var/ossec/bin/ossec-control restart              # OSSEC agent 재시작

id cloudy
id hacker
# id: 'hacker': no such user    >> 미존재 계정 접속 실패 확인용

# (cloudy@ossec) 없는 계정으로 DNS에 SSH 시도
ssh hacker@192.168.16.155
# Permission denied, please try again.
sudo grep -m 1 -B 4 "hacker" /var/ossec/logs/alerts/alerts.log
# ** Alert 1790755188.7899: - syslog,sshd,invalid_login,authentication_failed,
# 2026 Sep 30 07:59:48 (dns) 192.168.16.155->/var/log/auth.log
# Rule: 5710 (level 5) -> 'Attempt to login using a non-existent user'
# Src IP: 192.168.16.162
# 2026-09-30T07:59:47.894415+00:00 dns sshd[3616]: Invalid user hacker from 192.168.16.162 port 35806
