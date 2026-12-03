# 02. 서버 구축 및 연결

> Half Security Lab 포트폴리오의 서버 파트입니다. ([레포 메인](../README.md))

## 목표

- 토폴로지 내부망(`192.168.0.0/16`)의 서브넷 `192.168.16.0/24`에 보안관제용 서버 8대를 구축한다.
- 감시 대상 서버(web-db, DNS)에 에이전트·클라이언트를 설치해 관제 서버로 로그와 지표가 실제로 전달되는지 **연결과 탐지 테스트로 입증**한다.
- 수업에서 다룬 rsyslog + LogAnalyzer 로그 서버를 web-db에 구성한다.
- Snort에 임의 Rule 3개를 작성해 Kali 공격 트래픽을 탐지하고, pfSense로 Remote Access VPN을 구성한다.

## 환경

| 항목 | 내용 |
|---|---|
| 기간 | 2026.09.29 ~ 2026.10.01 |
| 가상화 | Oracle VirtualBox, 모든 VM **어댑터에 브리지** (pfSense LAN만 내부 네트워크 `intnet`) |
| 네트워크 | `192.168.16.0/24`, 게이트웨이 `192.168.16.1`, DNS `8.8.8.8` / `8.8.4.4` |
| 서버 OS | Ubuntu Server 24.04 (minimized), 계정 `cloudy` / pfSense CE 2.7.2 |
| 관리 PC | Windows 11, `192.168.16.148` (PuTTY, 브라우저, OpenVPN GUI) |
| 공격 PC | Kali Linux, `192.168.16.53` |

| 서버 | 호스트명 | IP | 사양 (RAM / CPU / Disk) | 소프트웨어 |
|---|---|---|---|---|
| DNS | dns | 192.168.16.155 | 2GB / 1 / 20GB | bind9 |
| web-db | webagent | 192.168.16.90 | 2GB / 2 / 25GB | Apache 2.4.58, MariaDB 10.11.14, PHP 8.3, LogAnalyzer 4.1.13 |
| Wazuh | wazuh | 192.168.16.102 | 8GB / 4 / 50GB | Wazuh 4.9.2 All-in-one |
| PMM | pmm | 192.168.16.106 | 4GB / 2 / 25GB | PMM 3.9.1 (Docker `percona/pmm-server:3`) |
| OSSEC | ossec | 192.168.16.162 | 2GB / 1 / 20GB | OSSEC HIDS 4.1.0 (Atomicorp) |
| Zabbix | zabbix | 192.168.16.163 | 2GB / 2 / 25GB | Zabbix 7.0.31 LTS |
| Snort | snort | 192.168.16.147 | 2GB / 2 / 25GB | Snort 3.12.2.0 (DAQ 3.0.27, 소스 빌드) |
| pfSense | - | WAN 192.168.16.11 / LAN 10.10.10.254 | 2GB / 3 / 16GB | pfSense CE 2.7.2, OpenVPN |

### 연결 구성

```mermaid
flowchart LR
  subgraph TARGET[감시 대상]
    WEB[web-db .90<br/>+ LogAnalyzer]
    DNS[DNS bind9 .155]
  end
  subgraph MON[관제 / 수집 서버]
    WAZUH[Wazuh .102]
    PMM[PMM .106]
    OSSEC[OSSEC .162]
    ZBX[Zabbix .163]
  end
  WEB -- Wazuh agent --> WAZUH
  WEB -- pmm-agent --> PMM
  DNS -- OSSEC agent --> OSSEC
  DNS -- zabbix-agent2 --> ZBX
  DNS -- "rsyslog TCP 514" --> WEB
  KALI[Kali .53] -- "ICMP / SSH / HTTP" --> SNORT[Snort .147]
  PC[관리 PC .148] -- "OpenVPN UDP 1194" --> PF[pfSense WAN .11]
```

| 보내는 쪽 | 연결 수단 | 받는 쪽 | 수집 내용 |
|---|---|---|---|
| web-db | Wazuh agent 4.9.2 | Wazuh | 보안 로그, 시스템 변경, 이상 징후 |
| web-db | PMM client (pmm-agent) | PMM | MariaDB 쿼리·접속·성능 지표 |
| DNS | OSSEC agent 4.1.0 | OSSEC | 로그인 실패, 파일 변경 |
| DNS | Zabbix agent2 | Zabbix | CPU, 메모리, 디스크 |
| DNS | rsyslog (TCP 514) | web-db LogAnalyzer | 시스템 로그 전체 → DB 저장 |
| Kali | 공격 트래픽 | Snort | Rule 3개 탐지 경고 |
| 관리 PC | OpenVPN UDP 1194 | pfSense | VPN 인증, 터널 IP 할당 |

## 폴더 구성

```
02-server-build/
├── README.md
├── configs/    실제로 수정한 설정 파일 (민감정보는 <PASSWORD> 등으로 가림)
├── scripts/    서버별 실제 실행 명령어 기록 (00 ~ 08)
├── images/     검증 캡처 23장
├── web/        web-db에 배포한 사이트 index.html
└── reports/    제출 보고서(5p) + 보완 기술 보고서
```

> **scripts/ 안내** : 한 번에 실행하는 자동화 스크립트가 아니라, 실제로 입력한 명령어와 주요 출력(주석)을 순서대로 기록한 파일입니다.
> vim 편집·웹 화면 작업이 중간에 들어 있습니다.

> **민감정보** : 비밀번호는 `<PASSWORD>`, OSSEC 에이전트 키는 `<OSSEC_AGENT_KEY>`로 가렸습니다. 모든 IP는 실습용 사설 대역입니다.

---

## 진행 단계

### 0. 공통 : 고정 IP

서버 IP가 바뀌면 에이전트 연결이 끊어지므로 모든 Ubuntu 서버는 설치 직후 DHCP 주소를 netplan 고정 IP로 바꾸고,
재부팅 후 cloud-init이 덮어쓰지 않도록 네트워크 자동 설정을 비활성화했습니다.

`configs/netplan_50-cloud-init.yaml`

```yaml
# /etc/netplan/50-cloud-init.yaml  (모든 Ubuntu 서버 공통, addresses만 서버별로 다름)
# DNS .155 / web-db .90 / Wazuh .102 / PMM .106 / OSSEC .162 / Zabbix .163 / Snort .147
network:
  version: 2
  ethernets:
    enp0s3:
      dhcp4: false
      addresses:
        - 192.168.16.155/24
      routes:
        - to: default
          via: 192.168.16.1
      nameservers:
        addresses: [8.8.8.8, 8.8.4.4]
```

<details>
<summary>실행한 명령어 전체 보기 (<code>scripts/00_common_netplan.sh</code>)</summary>

```bash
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
```

</details>


### 1. DNS 서버 (bind9)

내부 서버를 이름으로 찾을 수 있도록 내부 전용 도메인 `cloudy.internal`을 만들고, 모르는 이름은 구글 DNS로 넘기도록(`forward only`) 설정했습니다.

`configs/db.cloudy.internal`

```
; /etc/bind/db.cloudy.internal  (DNS 서버 bind9, 192.168.16.155)
$TTL 86400
@       IN      SOA     ns.cloudy.internal. root.cloudy.internal. (
                        2026093001      ; Serial
                        3600            ; Refresh
                        900             ; Retry
                        604800          ; Expire
                        86400 )         ; Negative Cache TTL

@       IN      NS      ns.cloudy.internal.

ns      IN      A       192.168.16.155
dns     IN      A       192.168.16.155
web     IN      A       192.168.16.90
wazuh   IN      A       192.168.16.102
pmm     IN      A       192.168.16.106
ossec   IN      A       192.168.16.162
zabbix  IN      A       192.168.16.163
```

`configs/named.conf.local`

```
// /etc/bind/named.conf.local  (DNS 192.168.16.155)
zone "cloudy.internal" {
        type master;
        file "/etc/bind/db.cloudy.internal";
};
```

`configs/named.conf.options.excerpt`

```
// /etc/bind/named.conf.options  (추가한 부분, :set nu 기준 21~25)
        forwarders {
                8.8.8.8;
                8.8.4.4;
        };
        forward only;
```

<details>
<summary>실행한 명령어 전체 보기 (<code>scripts/01_dns.sh</code>)</summary>

```bash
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
```

</details>


**검증** : 관리 PC에서 구축 전후 `nslookup` 비교 → PC DNS를 .155로 지정하고 브라우저에서 `web.cloudy.internal` 접속

| 구축 전 : 8.8.8.8은 cloudy.internal을 모름 | 구축 후 : .155에 조회 → web = 192.168.16.90 |
|---|---|
| ![](images/01_dns_before.jpg) | ![](images/02_dns_after.jpg) |
| **named active, 존 로드 (serial 2026093001)** | **도메인으로 web-db 사이트 접속 성공** |
| ![](images/03_dns_status.jpg) | ![](images/04_dns_domain_web.jpg) |

### 2. web-db 서버 + LogAnalyzer

Wazuh·PMM이 감시하는 대상(Victim) 서버입니다. Apache 기본 페이지 대신 서버 구축 현황을 정리한 사이트([`web/index.html`](web/index.html))를 배포했고,
DNS의 로그를 받아 MariaDB에 저장하고 웹으로 조회하는 로그 서버(LogAnalyzer) 역할도 맡습니다.

```
DNS rsyslog ──(@@ TCP 514)──▶ web-db rsyslog ──(ommysql)──▶ MariaDB Syslog.SystemEvents ──▶ LogAnalyzer 웹 (/loganalyzer)
```

`configs/rsyslog_web-db.conf`

```
# /etc/rsyslog.conf  (web-db 192.168.16.90, 추가한 부분)
# --- 다른 서버의 로그를 514 포트로 수신 (56, 59번 줄) ---
$ModLoad imudp
$InputUDPServerRun 514

$ModLoad imtcp
$InputTCPServerRun 514

# --- 최하단 : 받은 로그를 MariaDB Syslog DB에 저장 (DB서버 IP, DB 이름, DB 계정, 비밀번호) ---
$ModLoad ommysql
*.* :ommysql:127.0.0.1,Syslog,rsyslog,<PASSWORD>
```

`configs/rsyslog_dns.conf`

```
# /etc/rsyslog.conf  (DNS 192.168.16.155, 맨 아래에 추가한 부분)
*.* @@192.168.16.90:514
```

<details>
<summary>실행한 명령어 전체 보기 (<code>scripts/02_web-db_loganalyzer.sh</code>)</summary>

```bash
#!/bin/bash
# =====================================================================
# 02. web-db 서버 (Apache2 + MariaDB + PHP) + LogAnalyzer - 192.168.16.90
#     DNS(192.168.16.155) rsyslog → web-db rsyslog → MariaDB(Syslog) → LogAnalyzer 웹
# ※ 고정 IP 설정은 00_common_netplan.sh 와 동일 (IP만 192.168.16.90)
# ※ Wazuh agent 설치 → 03_wazuh.sh / PMM client 설치 → 06_pmm.sh
# ※ 실행 기록 (vim 편집, 웹 마법사 단계 포함)
# =====================================================================

# ---------- 0. 기본 준비 ----------
ip -br -c a
# enp0s3  UP  192.168.16.90/24 metric 100
sudo apt update -y && sudo apt upgrade -y
sudo apt install -y iputils-ping vim

ping -c 3 192.168.16.102
# 3 packets transmitted, 3 received, 0% packet loss
#  >> Wazuh agent 로 등록하기 전에 ping 되는지 확인함

# ---------- 1. 웹 + DB 설치 ----------
sudo apt install -y apache2 mariadb-server php libapache2-mod-php php-mysql
# apache2 : 웹 서버 / mariadb-server : DB / libapache2-mod-php : Apache에서 PHP 실행 / php-mysql : PHP → DB 연결
sudo systemctl enable --now apache2 mariadb           # systemctl start / enable 한번에
sudo systemctl status apache2 mariadb
#   mariadb.service - MariaDB 10.11.14 database server
#   apache2.service - The Apache HTTP Server          >> active / enable 확인 완료

# ---------- 2. 사이트 배포 : Apache 기본 페이지보다 먼저 나오게 ----------
sudo mv /var/www/html/index.html /var/www/html/index.html.bak    # Apache 기본 페이지 백업
ls /var/www/html
# index.html.bak
sudo vim /var/www/html/index.html                     # web/index.html 내용 붙여넣기
ls -l /var/www/html
# -rw-r--r-- 1 root root 58481 Oct  1 08:17 index.html
# -rw-r--r-- 1 root root 10671 Sep 29 06:22 index.html.bak

# ---------- 3. 로그 수신 서버 설정 (web-db) ----------
sudo apt install -y rsyslog rsyslog-doc
systemctl status rsyslog --no-pager
# ● rsyslog.service - System Logging Service
#      Loaded: loaded (/usr/lib/systemd/system/rsyslog.service; enabled; preset: enabled)

sudo vim /etc/rsyslog.conf                            # 추가 → configs/rsyslog_web-db.conf
#   $ModLoad imudp
#   $InputUDPServerRun 514
#
#   $ModLoad imtcp
#   $InputTCPServerRun 514
grep -n "514" /etc/rsyslog.conf
# 18:#input(type="imudp" port="514")
# 22:#input(type="imtcp" port="514")
# 56:$InputUDPServerRun 514
# 59:$InputTCPServerRun 514

sudo systemctl restart rsyslog
sudo apt install -y net-tools lsof                    # 포트 확인 도구 (netstat, lsof)

# ---------- 4. DNS가 로그를 web-db로 보내도록 설정 (cloudy@dns) ----------
sudo vim /etc/rsyslog.conf                            # 맨 아래 추가 → configs/rsyslog_dns.conf
#   *.* @@192.168.16.90:514          (*.* 모든 로그 / @@ TCP 전송 / @ 하나면 UDP)
sudo systemctl restart rsyslog
tail -n 3 /etc/rsyslog.conf
# $IncludeConfig /etc/rsyslog.d/*.conf
# *.* @@192.168.16.90:514

# --- DNS의 로그가 web-db에 들어오는지 확인 (캡처 08_la_transfer.jpg) ---
# (cloudy@webagent)
sudo tail -f /var/log/syslog
# (cloudy@dns)
sudo systemctl restart named
# (cloudy@webagent 창)
# 2026-10-01T09:58:23+00:00 dns named[932]: zone cloudy.internal/IN: loaded serial 2026093001
# 2026-10-01T09:58:23+00:00 dns named[932]: all zones loaded
# 2026-10-01T09:58:23+00:00 dns named[932]: running
# 2026-10-01T09:58:23+00:00 dns systemd[1]: Started named.service - BIND Domain Name Server.

# ---------- 5. rsyslog-mysql 설치 + Syslog DB 만들기 (web-db) ----------
sudo apt install -y rsyslog-mysql
# Configure database for rsyslog-mysql with dbconfig-common? [yes/no] no   ← DB는 직접 만듦
dpkg -L rsyslog-mysql
#   /usr/share/dbconfig-common/data/rsyslog-mysql/install/mysql      ← 테이블 생성 SQL 파일
cat /usr/share/dbconfig-common/data/rsyslog-mysql/install/mysql      # SQL 파일 내용(CREATE 문) 확인

sudo mysql -e "CREATE DATABASE Syslog;"              # Syslog DB 만들기
sudo mysql Syslog < /usr/share/dbconfig-common/data/rsyslog-mysql/install/mysql   # 테이블 만들기

sudo mysql
#   MariaDB [(none)]> show databases;      → Syslog 확인
#   MariaDB [(none)]> use Syslog;
#   MariaDB [Syslog]> show tables;
#   | SystemEvents           |
#   | SystemEventsProperties |
#   MariaDB [Syslog]> exit

# rsyslog 전용 DB 계정 만들기
sudo mysql
#   MariaDB [(none)]> grant all privileges on Syslog.* to 'rsyslog'@'localhost' identified by '<PASSWORD>';
#   MariaDB [(none)]> flush privileges;
#   MariaDB [(none)]> exit

# rsyslog가 로그를 DB에 저장하도록 설정
sudo vim /etc/rsyslog.conf                            # 최하단에 추가
#   $ModLoad ommysql
#   *.* :ommysql:127.0.0.1,Syslog,rsyslog,<PASSWORD>      (DB서버 IP, DB 이름, DB 계정, 비밀번호)
sudo systemctl restart rsyslog
tail -n 4 /etc/rsyslog.conf
# $InputTCPServerRun 514
#
# $ModLoad ommysql
# *.* :ommysql:127.0.0.1,Syslog,rsyslog,<PASSWORD>

sudo mysql -e "select count(*) from Syslog.SystemEvents;"
# | count(*) |
# |       63 |

# --- DNS 로그도 DB에 들어가는지 확인 ---
# 1) (cloudy@dns) 로그 만들기
sudo systemctl restart named
# 2) (cloudy@webagent) 서버별 로그 개수 확인
sudo mysql -e "select FromHost, count(*) from Syslog.SystemEvents group by FromHost;"
# | FromHost | count(*) |
# | dns      |       82 |
# | webagent |      188 |

# ---------- 6. LogAnalyzer 4.1.13 다운로드 + 압축 해제 ----------
sudo apt install -y wget
wget http://download.adiscon.com/loganalyzer/loganalyzer-4.1.13.tar.gz -P /tmp    # -P : 저장할 경로
tar -xzvf /tmp/loganalyzer-4.1.13.tar.gz -C /tmp       # -x 풀기 -z gzip -v 목록 출력 -f 파일 / -C 풀 위치
ls /tmp/loganalyzer-4.1.13
# COPYING  ChangeLog  INSTALL  contrib  doc  src

# Apache 폴더로 옮기고 설정 파일 준비
sudo mkdir /var/www/html/loganalyzer
sudo cp -r /tmp/loganalyzer-4.1.13/src/* /var/www/html/loganalyzer
sudo cp /tmp/loganalyzer-4.1.13/contrib/configure.sh /var/www/html/loganalyzer

cd /var/www/html/loganalyzer
sudo bash configure.sh                                 # 빈 config.php 생성 + 쓰기 권한(666) 부여
ls -l config.php
# -rw-rw-rw- 1 root root 0 Oct  1 10:25 config.php

# ---------- 7. 브라우저 설치 마법사 ----------
# http://192.168.16.90/loganalyzer/   (메인 계정 admin / <PASSWORD>)
#   ※ 아래 입력값은 수업 노트(2026.08.25) 기준
#   Basic Configuration : Enable User Database Yes / DB Syslog / DB User rsyslog / <PASSWORD>
#   Create the first source : Source Type MYSQL Native / DB Syslog / Table SystemEvents / rsyslog / <PASSWORD>

# ---------- 8. 트러블슈팅 : 접속 시 HTTP 500 ----------
sudo tail -n 20 /var/log/apache2/error.log
# PHP Fatal error:  Uncaught mysqli_sql_exception: Unknown column 'processid' in 'SELECT'
#   in /var/www/html/loganalyzer/classes/logstreamdb.class.php:1682
# 원인 : LogAnalyzer 4.1.13이 조회하는 processid 컬럼이 rsyslog 기본 SystemEvents 테이블에 없음
sudo mysql -e "ALTER TABLE Syslog.SystemEvents ADD processid VARCHAR(60) NOT NULL DEFAULT '';"
sudo mysql -e "SHOW COLUMNS FROM Syslog.SystemEvents LIKE 'processid';"
# | Field     | Type        | Null | Key | Default | Extra |
# | processid | varchar(60) | NO   |     |         |       |

# ---------- 9. 조회 테스트 (캡처 09_la_search.jpg) ----------
# 관리 PC에서 PuTTY로 DNS(.155)에 접속하며 비밀번호를 일부러 2번 틀린 뒤 로그인
# LogAnalyzer 검색창 : source:dns
#   Failed password for cloudy from 192.168.16.148 port 55794 ssh2
#   pam_unix(sshd:auth): authentication failure ...
#   Accepted password for cloudy from 192.168.16.148 port 55794 ssh2

# ---------- 10. 상태 확인 (캡처 07_web_files.jpg) ----------
ls -l /var/www/html
# drwxr-xr-x 13 root root  4096 Oct  1 10:25 loganalyzer
systemctl is-active apache2 mariadb rsyslog
# active / active / active
```

</details>


**검증 : 웹 서비스**

| 사이트 메인 | 서버 카드 클릭 → 상세 페이지 | 배포 파일, 서비스 상태 |
|---|---|---|
| ![](images/05_web_main.jpg) | ![](images/06_web_detail.jpg) | ![](images/07_web_files.jpg) |

**검증 : LogAnalyzer** — `select FromHost, count(*) ... group by FromHost` 결과 dns 82건, webagent 188건으로 두 서버 로그가 모두 DB에 저장되는 것을 확인

| DNS에서 named 재시작 → web-db에 바로 수신 | DNS SSH 비밀번호를 틀린 뒤 `source:dns` 검색 |
|---|---|
| ![](images/08_la_transfer.jpg) | ![](images/09_la_search.jpg) |

### 3. Wazuh 서버 (SIEM)

매니저·인덱서·대시보드를 한 대에 설치(All-in-one)하고, web-db에 에이전트를 설치해 매니저(192.168.16.102)에 등록했습니다.

<details>
<summary>실행한 명령어 전체 보기 (<code>scripts/03_wazuh.sh</code>)</summary>

```bash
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
```

</details>


| Endpoints : ubuntu-WEBdb-agent (ID 001) active | Threat Hunting : 포트 변화(rule 533), rootcheck(rule 510) |
|---|---|
| ![](images/10_wazuh_agents.jpg) | ![](images/11_wazuh_events.jpg) |

*Listened ports status changed (level 7)* 는 web-db에 rsyslog 514 포트가 새로 열린 것을 Wazuh가 탐지한 기록으로, 구성 변화가 실제로 관제되고 있음을 보여줍니다.

### 4. OSSEC 서버 (HIDS)

서버에서 에이전트(dns)를 등록해 인증 키를 발급하고, DNS 에이전트에 서버 IP와 키를 입력해 암호화 통신(`secure`)으로 연결했습니다.

`configs/ossec_server.conf.excerpt`

```xml
<!-- /var/ossec/etc/ossec.conf  (OSSEC 서버 192.168.16.162, 수정한 부분) -->
<!-- 5번 줄 -->
    <email_notification>no</email_notification>

<!-- 116~119번 줄 -->
  <remote>
    <connection>secure</connection>
    <allowed-ips>192.168.16.0/24</allowed-ips>
  </remote>
```

`configs/ossec_agent.conf.excerpt`

```xml
<!-- /var/ossec/etc/ossec.conf  (OSSEC 에이전트 = DNS 192.168.16.155, 수정한 부분) -->
<ossec_config>
  <client>
    <server-ip>192.168.16.162</server-ip>
  </client>
```

<details>
<summary>실행한 명령어 전체 보기 (<code>scripts/04_ossec.sh</code>)</summary>

```bash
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
```

</details>


| agent_control -l : dns Active | 없는 계정(hacker)으로 SSH 시도 → Rule 5710 경고 |
|---|---|
| ![](images/12_ossec_agents.jpg) | ![](images/13_ossec_alert.jpg) |

### 5. Zabbix 서버 (NMS)

Apache + PHP-FPM + MariaDB 위에 Zabbix 7.0을 설치하고, DNS에 agent2를 설치해 호스트(`dns`, 템플릿 *Linux by Zabbix agent*)로 등록했습니다.

`configs/zabbix_server.conf.excerpt`

```
# /etc/zabbix/zabbix_server.conf  (Zabbix 192.168.16.163, sudo grep -n "^DB" 결과)
105:DBName=my_zabbix_db
121:DBUser=cloudy
130:DBPassword=<PASSWORD>
```

`configs/zabbix_agent2_dns.conf.excerpt`

```
# /etc/zabbix/zabbix_agent2.conf  (DNS 192.168.16.155)
# sudo grep -n -E "^Server=|^ServerActive=|^Hostname=" 결과
82:Server=192.168.16.163
137:ServerActive=192.168.16.163
148:Hostname=dns
```

`configs/php-fpm_www.conf.excerpt`

```ini
; /etc/php/8.3/fpm/pool.d/www.conf  (Zabbix 192.168.16.163, 파일 끝에 추가한 부분)
php_value[max_execution_time] = 300
php_value[memory_limit] = 128M
php_value[post_max_size] = 16M
php_value[upload_max_filesize] = 2M
php_value[max_input_time] = 300
php_value[max_input_vars] = 10000
php_value[always_populate_raw_post_data] = -1
php_value[date.timezone] = Asia/Seoul
```

<details>
<summary>실행한 명령어 전체 보기 (<code>scripts/05_zabbix.sh</code>)</summary>

```bash
#!/bin/bash
# =====================================================================
# 05. Zabbix 서버 (NMS, 7.0 LTS) - 192.168.16.163
#     + DNS(192.168.16.155)에 Zabbix agent2 설치
# ※ 고정 IP 설정은 00_common_netplan.sh 와 동일 (IP만 192.168.16.163)
# =====================================================================

# ---------- Zabbix 서버 (cloudy@zabbix) ----------
# >> 웹 + PHP, DB 설치 먼저
sudo apt update -y
sudo apt install apache2 php php-fpm mariadb-server -y
# 웹 - 브라우저 zabbix화면 / php - zabbix 실행 언어 / db - 수집 데이터, 설정 저장용

# Zabbix 저장소 추가
sudo wget https://repo.zabbix.com/zabbix/7.0/ubuntu/pool/main/z/zabbix-release/zabbix-release_7.0-1+ubuntu24.04_all.deb
sudo dpkg -i zabbix-release_7.0-1+ubuntu24.04_all.deb  # 받은 패키지 설치 → apt에 Zabbix 저장소 주소 등록
sudo apt update -y

# Zabbix 프로그램 설치
sudo apt install -y zabbix-server-mysql zabbix-frontend-php zabbix-apache-conf zabbix-sql-scripts zabbix-agent2 php-mysql php-gd php-bcmath php-net-socket

# MariaDB 시작 + 보안 설정
sudo systemctl start mariadb
sudo mysql_secure_installation
#   Enter current password for root (enter for none):
#   Switch to unix_socket authentication [Y/n] y
#   Change the root password? [Y/n] y
#   New password: <PASSWORD>
#   Re-enter new password: <PASSWORD>
#   Remove anonymous users? [Y/n] y               < 익명 접속계정 삭제
#   Disallow root login remotely? [Y/n] y         < 외부접속 차단
#   Remove test database and access to it? [Y/n] y
#   Reload privilege tables now? [Y/n] y

# Zabbix용 DB와 계정 만들기
sudo mysql -u root -p
#   MariaDB [(none)]> create database my_zabbix_db character set utf8 collate utf8_bin;
#   MariaDB [(none)]> show databases;
#   MariaDB [(none)]> create user 'cloudy'@'localhost' identified by '<PASSWORD>';
#   MariaDB [(none)]> grant all privileges on my_zabbix_db.* to 'cloudy'@'localhost' with grant option;
#   MariaDB [(none)]> flush privileges;
#   MariaDB [(none)]> exit

# DB에 Zabbix 초기 데이터 넣기
sudo ls /usr/share/zabbix-sql-scripts/mysql/
# option-patches  proxy.sql  server.sql.gz (확인)
sudo zcat /usr/share/zabbix-sql-scripts/mysql/server.sql.gz | mysql --default-character-set=utf8mb4 -ucloudy -p'<PASSWORD>' my_zabbix_db
#  >> 초기 데이터 삽입

mysql -u cloudy -p
#   MariaDB [(none)]> use my_zabbix_db;
#   MariaDB [my_zabbix_db]> show tables;          → 203 rows in set
#   MariaDB [my_zabbix_db]> select username from users;   → Admin, guest
#   MariaDB [my_zabbix_db]> exit

# Zabbix 서버에 DB 정보 알려 주기
sudo cp /etc/zabbix/zabbix_server.conf ~/zabbix_server.conf.bak
sudo vim /etc/zabbix/zabbix_server.conf                # → configs/zabbix_server.conf.excerpt
sudo grep -n "^DB" /etc/zabbix/zabbix_server.conf      # DB로 시작하는 줄만 줄번호와 출력 (주석 제외)
# 105:DBName=my_zabbix_db
# 121:DBUser=cloudy
# 130:DBPassword=<PASSWORD>

# Zabbix 서버의 에이전트 설정 확인
sudo grep -n -E "^Server=|^ServerActive=|^Hostname=" /etc/zabbix/zabbix_agent2.conf
# 82:Server=127.0.0.1
# 137:ServerActive=127.0.0.1
# 148:Hostname=Zabbix server

# 서비스 시작
sudo systemctl restart apache2
sudo systemctl start zabbix-server zabbix-agent2
sudo systemctl enable apache2 zabbix-server zabbix-agent2
sudo systemctl status zabbix-server --no-pager
#      Active: active (running) since Thu 2026-10-01 01:48:36 UTC; 33s ago
#  > db설정 오류가 있을 경우 Active : failed 출력

# PHP 환경 설정 : Zabbix 요구 조건(실행시간, 업로드 크기 등) 맞추고 시간대 한국으로
sudo vim /etc/php/8.3/fpm/pool.d/www.conf              # → configs/php-fpm_www.conf.excerpt
sudo tail /etc/php/8.3/fpm/pool.d/www.conf
sudo systemctl restart apache2 php8.3-fpm

# 웹 설정 마법사 : http://192.168.16.163/zabbix
#   Check of pre-requisites → System locale  C  en_US  Fail
# locale(언어) 설정 : Zabbix 웹 화면은 메뉴, 날짜 표시 등을 위해 언어설정이 필수
sudo apt install -y locales
sudo dpkg-reconfigure locales
#   Locales to be generated: 97        (en_US.UTF-8)
#   Default locale for the system environment: 3
sudo systemctl restart apache2 php8.3-fpm
# DB 연결 설정 (Configure DB connection) → 마법사 완료 → 웹 로그인 Admin / <PASSWORD>

# ---------- DNS 서버에 Zabbix 에이전트 설치 (cloudy@dns) ----------
sudo apt update -y
sudo wget https://repo.zabbix.com/zabbix/7.0/ubuntu/pool/main/z/zabbix-release/zabbix-release_7.0-2+ubuntu24.04_all.deb
ls
sudo dpkg -i zabbix-release_7.0-2+ubuntu24.04_all.deb
sudo apt update -y

sudo apt install -y zabbix-agent2
sudo systemctl status zabbix-agent2 --no-pager
#      Active: active (running) since Thu 2026-10-01 02:29:39 UTC; 8s ago

# DNS 에이전트 설정 파일 수정
sudo cp /etc/zabbix/zabbix_agent2.conf ~/zabbix_agent2.conf.bak
sudo vim /etc/zabbix/zabbix_agent2.conf                # → configs/zabbix_agent2_dns.conf.excerpt
sudo grep -n -E "^Server=|^ServerActive=|^Hostname=" /etc/zabbix/zabbix_agent2.conf
# 82:Server=192.168.16.163
# 137:ServerActive=192.168.16.163
# 148:Hostname=dns

# ---------- Zabbix 서버 방화벽 설정 (cloudy@zabbix) ----------
sudo iptables -L
# sudo: iptables: command not found
sudo apt install -y firewalld
sudo firewall-cmd --permanent --add-port=10051/tcp    # 에이전트 → 서버 (active check) 포트
sudo firewall-cmd --permanent --add-service=http      # 웹 화면
sudo firewall-cmd --reload

# 웹 화면에서 DNS 호스트 등록
#   Data collection → Hosts → Create host
#   Host name : dns / Templates : Linux by Zabbix agent / Interfaces : Agent 192.168.16.155 : 10050

# ---------- DNS 에이전트 재시작 (cloudy@dns) ----------
sudo systemctl restart zabbix-agent2
sudo systemctl enable zabbix-agent2
sudo systemctl status zabbix-agent2 --no-pager
```

</details>


| Hosts : dns ZBX 초록(연결), Items 75 · Triggers 30 |
|---|
| ![](images/14_zabbix_hosts.jpg) |
| **Latest data : CPU · 메모리 · 디스크 수집** |
| ![](images/15_zabbix_latest.jpg) |

### 6. PMM 서버 (DB 모니터링)

PMM 서버를 Docker로 실행하고, web-db에 PMM 클라이언트를 설치해 노드로 등록한 뒤 조회 권한만 가진 계정으로 MariaDB를 `MySQL-Primary` 서비스로 추가했습니다.

<details>
<summary>실행한 명령어 전체 보기 (<code>scripts/06_pmm.sh</code>)</summary>

```bash
#!/bin/bash
# =====================================================================
# 06. PMM 서버 (DB 모니터링, PMM 3.9.1 / Docker) - 192.168.16.106
#     + web-db(192.168.16.90)에 PMM client 설치, MariaDB 등록
# ※ 고정 IP 설정은 00_common_netplan.sh 와 동일 (IP만 192.168.16.106)
# =====================================================================

# ---------- Docker 설치 (cloudy@pmm) ----------
sudo apt install -y ca-certificates curl gnupg
# ca-certificates: https 사이트의 인증서가 믿을 만한지 확인하는 인증서 모음
# curl: 인터넷에서 파일을 받아 오는 도구 / gnupg: GPG 키를 다루는 도구

sudo install -m 0755 -d /etc/apt/keyrings              # 폴더 생성
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | sudo gpg --dearmor -o /etc/apt/keyrings/docker.gpg
# Docker GPG 키 받아서 저장
sudo chmod a+r /etc/apt/keyrings/docker.gpg            # 모든 유저 읽기 권한
ls /etc/apt/keyrings/
# docker.gpg

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
cat /etc/apt/sources.list.d/docker.list
# deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu noble stable

sudo apt update -y
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
# Docker, 컨테이너 실행 및 관리 도구, 이미지 생성도구 설치
sudo systemctl enable --now docker                     # Docker 서비스 실행 + 자동 시작 등록
sudo docker run hello-world                            # (test용) Hello from Docker!

# ---------- PMM 서버 실행 ----------
curl -fsSL https://www.percona.com/get/pmm | sudo /bin/bash
# PMM Server has been successfully setup on this system!
#         https://192.168.16.106:443/
# The default username is 'admin' and the password is '<PASSWORD>'

sudo docker ps                                         # 컨테이너 상태 확인
# ea53e9d5c27c   percona/pmm-server:3   "/opt/entrypoint.sh"   Up 2 minutes (healthy)   0.0.0.0:443->8443/tcp   pmm-server
# 웹 접속 : https://192.168.16.106  (admin / <PASSWORD>)

# ---------- web-db에 PMM 클라이언트 설치 (cloudy@webagent) ----------
sudo wget https://repo.percona.com/apt/percona-release_latest.generic_all.deb   # Percona 저장소 설정 패키지 받기
sudo dpkg -i percona-release_latest.generic_all.deb    # 받은 패키지 설치
sudo percona-release enable pmm3-client                # PMM3 클라이언트 저장소 켜기
sudo apt update -y
sudo apt install -y pmm-client                         # PMM 클라이언트 설치

sudo pmm-admin --version
# Version: 3.9.1

sudo pmm-admin config --server-insecure-tls --server-url=https://admin:<PASSWORD>@192.168.16.106:443
# --server-insecure-tls : PMM 서버의 자체 서명 인증서를 허용 / --server-url : PMM 서버 주소(관리자 계정 포함)
# Registered.
# pmm-agent is running.

# PMM용 MariaDB 모니터링 계정 만들기 (조회 권한만)
sudo mysql
#   MariaDB [(none)]> create user 'cloudy'@'localhost' identified by '<PASSWORD>' with max_user_connections 10;
#   MariaDB [(none)]> grant select, process, replication client, reload on *.* to 'cloudy'@'localhost';
#   MariaDB [(none)]> flush privileges;
#   MariaDB [(none)]> exit;

# PMM에 DB 등록
sudo pmm-admin add mysql --username=cloudy --password=<PASSWORD> --host=localhost --port=3306 --query-source=slowlog --environment=production MySQL-Primary
# MySQL Service added.
# Service name: MySQL-Primary

sudo pmm-admin status
# PMM Client:  Connected : true
# Agents:
#   mysqld_exporter        Running   42002
#   mysql_slowlog_agent    Waiting   0      ← MariaDB slow query log가 꺼져 있어 대기 (지표 수집에는 영향 없음)
#   vmagent                Running   42000
#   node_exporter          Running   42001

sudo pmm-admin list                                    # 검증 캡처 17_pmm_list.jpg

# ---------- 트러블슈팅 : 재부팅 후 컨테이너 unhealthy ----------
# (cloudy@pmm)
sudo docker restart pmm-server
# (cloudy@webagent)
sudo systemctl restart pmm-agent
```

</details>


| 대시보드 : Nodes 2, MySQL 1, QPS 56.0 | pmm-admin list / docker ps |
|---|---|
| ![](images/16_pmm_dashboard.jpg) | ![](images/17_pmm_list.jpg) |

### 7. Snort 서버 (NIDS, 임의 Rule 3개)

Snort 3를 소스에서 빌드하고, 과제 요구에 따라 임의 Rule 3개를 작성해 IDS 모드(탐지·경고, 차단 없음)로 Kali 트래픽을 탐지했습니다.

`configs/local.rules`

```
alert icmp 192.168.16.53 any -> 192.168.16.147 any (msg:"ICMP DDoS Attack"; sid:1000001; rev:2;)
alert tcp 192.168.16.53 any -> 192.168.16.147 22 (msg:"SSH Access Attempt"; sid:1000002; rev:2;)
alert tcp 192.168.16.53 any -> 192.168.16.147 80 (msg:"Web Hack"; sid:1000003; rev:2;)
```

`configs/snort.lua.excerpt`

```lua
-- /usr/local/etc/snort/snort.lua  (수정한 부분, sudo sed -n '24p;28p;195,202p' 결과)
HOME_NET = '192.168.16.0/24'
EXTERNAL_NET = '!$HOME_NET'

ips =
{
    -- (see also related path vars at the top of snort_defaults.lua)

    variables = default_variables,
    rules = [[
        include /usr/local/etc/snort/rules/local.rules
        ]]
}
```

`configs/snort3-nic.service`

```ini
[Unit]
Description=Set Snort 3 NIC in promiscuous mode and Disable GRO, LRO on boot
After=network.target

[Service]
Type=oneshot
ExecStart=/usr/sbin/ip link set dev enp0s3 promisc on
ExecStart=/usr/sbin/ethtool -K enp0s3 gro off lro off
TimeoutStartSec=0
RemainAfterExit=yes

[Install]
WantedBy=default.target
```

<details>
<summary>실행한 명령어 전체 보기 (<code>scripts/07_snort.sh</code>)</summary>

```bash
#!/bin/bash
# =====================================================================
# 07. Snort 서버 (NIDS, Snort 3.12.2.0 소스 빌드) - 192.168.16.147
#     공격자 : Kali Linux 192.168.16.53
# ※ 고정 IP 설정은 00_common_netplan.sh 와 동일 (IP만 192.168.16.147)
# =====================================================================

# --- 의존 패키지 설치 : 소스코드를 받아 직접 빌드하므로 빌드 도구 + 라이브러리 먼저 ---
sudo apt install build-essential libpcap-dev libpcre3-dev libnet1-dev zlib1g-dev luajit hwloc libdumbnet-dev bison flex liblzma-dev openssl libssl-dev pkg-config libhwloc-dev cmake cpputest libsqlite3-dev uuid-dev libcmocka-dev libnetfilter-queue-dev libmnl-dev autotools-dev libluajit-5.1-dev libunwind-dev libfl-dev libpcre2-dev -y

sudo apt install git -y                                # GitHub 소스코드 받아오는 도구

# --- libdaq (패킷 수집 라이브러리) 빌드 + 설치 ---
sudo git clone https://github.com/snort3/libdaq.git
cd libdaq/
sudo ./bootstrap
sudo ./configure
sudo make                                              # 소스 코드를 컴파일 (1~3분)
sudo make install                                      # 결과물을 /usr/local/lib 등에 복사

# --- gperftools 2.13 (메모리 관리 도구, --enable-tcmalloc 에 사용) ---
cd
sudo wget https://github.com/gperftools/gperftools/releases/download/gperftools-2.13/gperftools-2.13.tar.gz
sudo tar xzf gperftools-2.13.tar.gz                    # 압축 풀기
cd gperftools-2.13
sudo ./configure
sudo make
sudo make install

# --- Snort 3 소스 받기 + 빌드 ---
cd
sudo wget https://github.com/snort3/snort3/archive/refs/heads/master.zip
sudo apt install -y unzip
sudo unzip master.zip
cd snort3-master
sudo ./configure_cmake.sh --prefix=/usr/local --enable-tcmalloc    # >> build 폴더 생김
cd build
sudo make
sudo make install

sudo ldconfig                                          # 라이브러리 등록
sudo snort -V
#   o"  )~   Version 3.12.2.0
#            Using DAQ version 3.0.27

# --- NIC 설정 ---
cd
sudo ip link set dev enp0s3 promisc on                 # 무작위 모드 : 다른 컴퓨터로 가는 패킷까지 수신
sudo ethtool -k enp0s3 | grep receive-offload
# generic-receive-offload: on
sudo ethtool -K enp0s3 gro off lro off                 # GRO/LRO 끄기 : 패킷을 원래 형태로 탐지
sudo ethtool -k enp0s3 | grep receive-offload
# generic-receive-offload: off

# 재부팅해도 유지되게 서비스 등록 (promisc on / gro off 는 임시 설정)
sudo touch /etc/systemd/system/snort3-nic.service
sudo vim /etc/systemd/system/snort3-nic.service        # → configs/snort3-nic.service
sudo cat /etc/systemd/system/snort3-nic.service
sudo systemctl daemon-reload
sudo systemctl start snort3-nic.service
sudo systemctl enable snort3-nic.service

# --- Snort 설정 (snort.lua) + 룰 파일 준비 ---
sudo mkdir -p /usr/local/etc/snort/rules               # rule 폴더
sudo touch /usr/local/etc/snort/rules/local.rules      # 빈 rule 파일

sudo cp /usr/local/etc/snort/snort.lua ~/snort.lua.bak
sudo vim /usr/local/etc/snort/snort.lua                # → configs/snort.lua.excerpt
sudo sed -n '24p;28p;195,202p' /usr/local/etc/snort/snort.lua
# HOME_NET = '192.168.16.0/24'
# EXTERNAL_NET = '!$HOME_NET'
#     variables = default_variables,
#     rules = [[
#         include /usr/local/etc/snort/rules/local.rules
#         ]]

sudo snort -c /usr/local/etc/snort/snort.lua           # 설정 파일 검사
#   Snort successfully validated the configuration (with 0 warnings).

sudo apt install -y apache2                            # >> IDS 탐지용 웹 (80번 룰 테스트용)

sudo vim /usr/local/etc/snort/rules/local.rules        # → configs/local.rules
sudo cat /usr/local/etc/snort/rules/local.rules
# alert icmp 192.168.16.53 any -> 192.168.16.147 any (msg:"ICMP DDoS Attack"; sid:1000001; rev:2;)
# alert tcp 192.168.16.53 any -> 192.168.16.147 22 (msg:"SSH Access Attempt"; sid:1000002; rev:2;)
# alert tcp 192.168.16.53 any -> 192.168.16.147 80 (msg:"Web Hack"; sid:1000003; rev:2;)

# --- 감시 시작 (검증용) ---
sudo snort -c /usr/local/etc/snort/snort.lua -R /usr/local/etc/snort/rules/local.rules -i enp0s3 -A alert_fast -s 65535 -k none
# -c 설정 파일 / -R 룰 파일 / -i 감시 인터페이스 / -A alert_fast 경고를 한 줄로 출력
# -s 65535 패킷 전체 길이 캡처 / -k none 가상환경 체크섬 오류 무시

# 1) ICMP DDoS Attack (sid:1000001)    Kali: ping -c 3 192.168.16.147
# 09/30-11:21:55.149403 [**] [1:1000001:2] "ICMP DDoS Attack" [**] [Priority: 0] {ICMP} 192.168.16.53 -> 192.168.16.147
#
# 2) SSH Access Attempt (sid:1000002)  Kali: ssh cloudy@192.168.16.147
# 09/30-11:39:49.916676 [**] [1:1000002:2] "SSH Access Attempt" [**] [Priority: 0] {TCP} 192.168.16.53:33472 -> 192.168.16.147:22
#
# 3) Web Hack (sid:1000003)            Kali: curl http://192.168.16.147 | head -n 10
# 09/30-12:10:25.927362 [**] [1:1000003:2] "Web Hack" [**] [Priority: 0] {TCP} 192.168.16.53:38792 -> 192.168.16.147:80
```

</details>


| Kali 동작 | 탐지 결과 |
|---|---|
| `ping -c 3 192.168.16.147` | ![](images/18_snort_icmp.jpg) |
| `ssh cloudy@192.168.16.147` | ![](images/19_snort_ssh.jpg) |
| `curl http://192.168.16.147` | ![](images/20_snort_web.jpg) |

### 8. pfSense (방화벽, Remote Access VPN)

자체 CA로 서버·사용자 인증서를 발급하고, 인증서와 계정을 모두 확인(SSL/TLS + User Auth)하는 OpenVPN 서버를 WAN UDP 1194에 구성했습니다.
콘솔·웹 GUI 작업이라 단계 기록은 [`scripts/08_pfsense_steps.md`](scripts/08_pfsense_steps.md)에 그대로 정리했습니다.

| OpenVPN 서버 : WAN / UDP4 1194 / 172.16.0.0/24 | 관리 PC : 연결, 172.16.0.2 할당 | 서버 로그 : authenticated → connected |
|---|---|---|
| ![](images/21_pfsense_ovpn_server.jpg) | ![](images/22_pfsense_vpn_client.jpg) | ![](images/23_pfsense_ovpn_log.jpg) |

---

## 결과

| 서버 | 연결 확인 / 테스트 | 결과 |
|---|---|---|
| DNS | 구축 전후 nslookup, 도메인으로 웹 접속 | 내부 이름 → IP 변환, `web.cloudy.internal` 접속 성공 |
| web-db | 브라우저 접속, 서비스 상태 | 사이트 서비스, apache2 · mariadb · rsyslog active |
| LogAnalyzer | DNS SSH 로그인 실패 → `source:dns` 검색 | DNS 로그 수신 · DB 저장 · 웹 조회 성공 |
| Wazuh | Endpoints, Threat Hunting | web-db 에이전트 active, 포트 변화 탐지 |
| OSSEC | 없는 계정으로 DNS SSH 접속 | dns 에이전트 Active, Rule 5710 (level 5) 경고 |
| Zabbix | Hosts, Latest data | dns ZBX 연결, CPU·메모리·디스크 수집 |
| PMM | 대시보드, pmm-admin list | MySQL-Primary 등록, 지표 수집 |
| Snort | Kali에서 ping / ssh / curl | Rule 3개 모두 탐지 |
| pfSense | 관리 PC에서 OpenVPN 접속 | 인증 성공, 터널 IP 172.16.0.2 할당 |

## 트러블슈팅

| # | 서버 | 증상 | 원인 | 해결 |
|---|---|---|---|---|
| 1 | Wazuh | `Wazuh dashboard server is not ready yet`, indexer `No space left on device` | LVM 논리 볼륨이 디스크 일부(24G)만 할당됨 | `sudo lvextend -r -l +100%FREE /dev/ubuntu-vg/ubuntu-lv` → 약 47G |
| 2 | web-db | LogAnalyzer HTTP 500, `Unknown column 'processid' in 'SELECT'` | LogAnalyzer 4.1.13이 조회하는 컬럼이 SystemEvents에 없음 | `ALTER TABLE Syslog.SystemEvents ADD processid VARCHAR(60) NOT NULL DEFAULT '';` |
| 3 | web-db | rsyslog.conf에 붙여넣은 줄 앞에 공백이 생김 | vim 자동 들여쓰기 | `:54,59s/^\s*//` |
| 4 | DNS → web-db | web-db rsyslog 재시작 후 DNS 로그가 안 들어옴 | DNS 쪽 TCP 연결이 끊긴 채 유지 | DNS에서 `sudo systemctl restart rsyslog` |
| 5 | DNS | 외부 이름 조회 SERVFAIL | 네트워크에서 루트 서버 직접 조회가 막힘 | `forwarders { 8.8.8.8; 8.8.4.4; };` + `forward only;` |
| 6 | OSSEC | DNS에 `/var/log/auth.log` 가 없어 SSH 로그 감시 불가 | minimized 이미지에 rsyslog 미설치 | DNS에 `rsyslog` 설치 후 에이전트 재시작 |
| 7 | Zabbix | 웹 마법사 사전 점검 `System locale : Fail` | locale 미생성 | `sudo dpkg-reconfigure locales` (en_US.UTF-8) |
| 8 | Zabbix | DB 비밀번호가 적용되지 않음 | `DBPassword`를 `DBpassword`로 잘못 입력 | 대소문자 수정 후 zabbix-server 재시작 |
| 9 | Zabbix | `iptables: command not found` | minimized 이미지 | `firewalld` 설치 후 10051/tcp, http 허용 |
| 10 | PMM | 재부팅 후 컨테이너 `unhealthy`, 클라이언트 연결 실패 | 컨테이너·에이전트 재연결 실패 | `sudo docker restart pmm-server`, web-db `sudo systemctl restart pmm-agent` |
| 11 | Snort | PuTTY 접속(.148)과 ping 응답까지 탐지됨 | 룰을 `any → $HOME_NET`으로 넓게 작성 | 출발지/목적지를 Kali → Snort로 한정, `rev:2` |
| 12 | pfSense | 패키지 설치 시 `Another instance of pfSense-upgrade is running` | LAN 게이트웨이(10.10.10.1, 없는 장비)가 default | Default gateway를 `LANGW` → `WAN_DHCP`로 변경 |
| 13 | pfSense | 호스트 PC에서 WebGUI 접속 불가 | WAN 쪽 웹 접속을 pf 방화벽이 차단, RFC1918 차단 | 콘솔 `pfctl -d`, 마법사에서 RFC1918·bogon 차단 해제 |
| 14 | pfSense | VPN 연결 후 PC 멈춤 | Redirect Gateway로 모든 트래픽이 pfSense 경유 | 테스트 후 연결 종료 |

## 보안 고려사항 및 개선점

실습 환경 구성을 우선하느라 운영 환경이라면 허용되지 않을 설정을 일부 남겼습니다. 기록에 드러난 항목과 실제 운영 시 개선 방안을 정리했습니다.

### 적용한 보안 설정

| 서버 | 내용 |
|---|---|
| OSSEC | 에이전트 통신 <code>secure</code>(키 기반 암호화), <code>allowed-ips</code>로 실습 대역만 허용 |
| PMM | 모니터링 계정에 select·process·replication client·reload만 부여, 동시 접속 10개 제한 |
| pfSense | OpenVPN을 인증서 + 계정 이중 인증(SSL/TLS + User Auth)으로 구성, 자체 CA 사용 |
| 공통 | 설정 파일은 모두 원본을 <code>~/*.bak</code>으로 백업 후 수정, 문법 검사 후 재시작 |
| Zabbix | <code>mysql_secure_installation</code>으로 익명 계정·원격 root 로그인·test DB 제거 |

### 남아 있는 위험과 개선 방안

| 분류 | 현재 (실습) | 위험 | 개선 방안 |
|---|---|---|---|
| 기본 / 약한 비밀번호 | PMM 관리자 계정을 기본값으로 사용(<code>pmm-admin config</code>에도 그대로 입력), Zabbix 웹 Admin 기본 비밀번호 변경 기록 없음, rsyslog DB 계정 비밀번호가 단순 문자열, 같은 비밀번호를 여러 서비스에 재사용 | 기본 계정 정보는 공개되어 있어 접속만 가능하면 관리자 권한 탈취. 재사용 시 하나가 유출되면 전체 서버로 확산 | 설치 직후 기본 비밀번호 변경, 서비스별로 다른 강한 비밀번호 사용, PMM은 서버 등록용 API 토큰(서비스 계정) 사용 |
| 평문 통신 | DNS → web-db 로그를 rsyslog 평문 TCP(514)로 전송, LogAnalyzer·Zabbix·pfSense WebGUI를 HTTP로 접속(pfSense는 마법사에서 HTTP로 되돌림), PMM·Wazuh는 자체 서명 인증서(<code>--server-insecure-tls</code>) | 같은 대역에서 스니핑 시 로그 내용과 웹 로그인 정보 노출, 인증서 검증을 끄면 중간자 공격에 취약 | rsyslog TLS 전송(gtls, 6514), 관리 웹은 HTTPS 적용, 내부 CA로 인증서 발급해 검증 활성화 |
| 방화벽 / 접근 제어 | pfSense WebGUI 접속을 위해 <code>pfctl -d</code>로 패킷 필터를 끄고 WAN에서 관리 화면 접속, RFC1918·bogon 차단 해제. Ubuntu 서버는 Zabbix(firewalld)를 제외하고 호스트 방화벽 미적용 | 필터 해제 동안 WAN 쪽 모든 접근이 허용되고, 관리 화면이 외부 쪽에 노출됨. 서버들은 열린 포트 전부 대역 내에서 접근 가능 | WAN 관리 접근은 관리 PC IP만 허용하는 규칙을 만든 뒤 필터 재활성화(또는 LAN·VPN에서만 관리), 각 서버에 ufw로 필요한 포트·출발지만 허용 |
| 파일 / DB 권한 | LogAnalyzer <code>configure.sh</code>가 만든 <code>config.php</code>가 666(누구나 쓰기) 권한 그대로, rsyslog 계정에 Syslog DB 전체 권한(all privileges) 부여 | 웹 서버 계정으로 설정 파일 변조 가능, 로그 저장 계정이 탈취되면 로그 삭제·변조로 흔적 은폐 가능 | 설치 후 <code>config.php</code>를 644로 변경하고 <code>install.php</code> 삭제, rsyslog 계정은 INSERT만, LogAnalyzer 조회 계정은 SELECT만 부여해 분리 |
| 탐지 룰 범위 | Snort 룰 3개를 출발지 Kali(.53) → 목적지 Snort(.147)로 한정, IDS 모드(탐지만)로 실행 | 검증 목적에는 맞지만 실제 공격자는 IP가 정해져 있지 않아 다른 출발지 공격은 탐지 못 함 | 출발지는 <code>$EXTERNAL_NET</code>/any로 두고 <code>detection_filter</code>·threshold로 오탐 조절, 필요 시 IPS(inline) 모드로 차단 |
| 검증 범위 | pfSense VPN은 인증·터널 IP 할당까지 확인, 터널을 통한 내부 서버 접근 테스트는 미진행(Redirect Gateway로 PC 멈춤) | VPN의 목적(내부 대역 접근)이 실제로 동작하는지 증빙 부족 | VPN 연결 상태에서 <code>ping</code>/<code>tracert 192.168.16.155</code>로 내부 접근 확인, Redirect Gateway 대신 내부 대역만 터널로 보내는 Split Tunnel 검토 |
| 가용성 / 운영 | Wazuh 인덱서 디스크 부족으로 대시보드 중단, 재부팅 후 PMM 컨테이너 unhealthy를 수동 재시작으로 복구 | 관제 서버가 멈추면 그 시간 동안 탐지·수집 공백 발생 | 관제 서버 자체를 Zabbix로 디스크·서비스 감시, Docker <code>--restart</code> 정책과 Wazuh 인덱스 보존 기간(ISM) 설정 |

## 보고서

- [제출본 (5p)](reports/server-build_report_submitted.pdf) : 과제 제출용 요약본
- [보완 기술 보고서](reports/server-build_technical_report.pdf) : 제출본에서 분량 때문에 뺀 설정 파일, 트러블슈팅, 구축 근거를 보완한 버전
