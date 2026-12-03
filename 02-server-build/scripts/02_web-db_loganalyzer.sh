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
