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
