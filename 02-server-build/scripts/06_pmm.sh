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
