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
