# 08. pfSense Remote Access VPN 구축 (2026.10.01)

pfSense는 콘솔 메뉴와 웹 GUI로 설정하므로 셸 스크립트 대신 실제 진행한 단계를 그대로 기록합니다.

```
[호스트 PC / 다른 PC]  ──OpenVPN(UDP 1194)──▶  [pfSense WAN: 192.168.16.11]
   터널 IP 172.16.0.x                                  │
                                              접근 허용: 192.168.16.0/24 (우리 서버들)
                                          [pfSense LAN: 10.10.10.254] (내부 네트워크)
```

- WAN : 브리지 연결 → 외부(호스트 PC, 다른 PC)가 VPN으로 접속하는 입구
- LAN : VirtualBox 내부 네트워크 → pfSense 안쪽 네트워크
- 터널 네트워크(172.16.0.0/24) : VPN에 접속한 사람이 받는 가상 IP

## [1] VM 생성 (VirtualBox)
```
VM Name : pfSense
OS : BSD / FreeBSD(64bit)
Hard : 16GB
Memory : 2048MB
CPU : 3 / PAE/NX, Nested VT-x 체크
부팅 순서 : 하드 -> 광
저장소 : pfSense-CE-2.7.2-RELEASE-amd64.iso
어댑터1 : 어댑터에 브리지 (Realtek PCIe GbE Family Controller #2) -> WAN
어댑터2 : 내부 네트워크 (intnet) -> LAN
```

## [2] pfSense 설치
```
Accept > Install > Continue with default keymap
Auto (ZFS) > Install > stripe > ada0 체크 > YES
Manual Configuration : No > Reboot
```

## [3] 부팅 후 기본 상태
```
WAN (wan) -> em0 -> v4/DHCP4: 192.168.16.11/24   >> VPN 접속 주소
LAN (lan) -> em1 -> v4: 192.168.1.1/24           >> 기본값 (변경 예정)
```

## [4] LAN IP 설정 (콘솔 메뉴 2번)
```
Enter an option : 2
interface : 2 (LAN)
Configure IPv4 address LAN interface via DHCP? n
LAN IPv4 address : 10.10.10.254
subnet bit count : 24
upstream gateway : 10.10.10.1
Should this gateway be set as the default gateway? y
Configure IPv6 via DHCP6? n
LAN IPv6 address : Enter
enable the DHCP server on LAN? n
revert to HTTP as the webConfigurator protocol? y

결과
WAN (wan) -> em0 -> v4/DHCP4: 192.168.16.11/24
LAN (lan) -> em1 -> v4: 10.10.10.254/24
```
> upstream gateway 10.10.10.1을 default로 지정한 것이 [9]의 패키지 설치 오류 원인이 됨 (트러블슈팅 참고)

## [5] 웹 접속 열기 (콘솔 메뉴 8번 = Shell)
```
Enter an option : 8
pfctl -d          >> pf disabled (WAN 쪽 웹 접속을 막는 방화벽 잠시 끄기)
웹 접속 : http://192.168.16.11  (WAN 주소로 접속)
  >> 화면에 나온 http://10.10.10.254 는 LAN 주소라 호스트 PC에서 접속 불가
```

## [6] 웹 초기 설정 마법사
```
Login : admin / <PASSWORD>   (초기 기본값)
Next > Next > General Information (그대로) Next
Time Server : 2.pfsense.pool.ntp.org (기본값) / Timezone : Asia/Seoul
WAN : DHCP 그대로
  RFC1918 - Block private networks from entering via WAN : 체크 해제
    >> WAN이 사설 대역(192.168.16.x)이라 켜두면 호스트 PC 접속도 차단됨
  Block bogon networks : 체크 해제
LAN : 그대로 Next
Admin Password : <PASSWORD> 로 변경
Reload > Finish > Accept > Close
  >> 너무 오래 걸리면 콘솔에서 pfctl -d 한 번 더

결과 : Status / Dashboard 접속 완료
  WAN 192.168.16.11 / LAN 10.10.10.254 (UP)
  Unable to check for updates, Netgate Services 계속 로딩
    >> LAN 게이트웨이(10.10.10.1)가 default라 인터넷 연결 안 됨
```

## [7] 인증서 생성 (System > Certificates)
OpenVPN은 인증서로 서로 진짜인지 확인하므로, 인증서를 발급해 주는 기관(CA)부터 생성합니다.
```
- Authorities > +Add
  Descriptive name : openVPN-Cloudy
  Method : Create an internal Certificate Authority
  Key : RSA 2048 / Digest : sha256 / Lifetime : 3650 / Common Name : internal-ca
  (선택) KR / Daegu / Daegu / Kload / Security
  > Save
  >> CA = 인증서를 발급하는 기관 (서버/사용자 인증서의 신분 보증)

- Certificates > +Add/Sign      (방금 만든 CA로 VPN 서버 인증서 발급)
  Method : Create an internal Certificate
  Descriptive name : openVPN-ServerCloudy
  Certificate authority : openVPN-Cloudy
  Common Name : cloudytest.com   (임의 지정, 동작 영향 없음)
  Certificate Type : Server Certificate   (★중요 : 기본값 User -> Server로 변경)
  > Save

  결과 : openVPN-ServerCloudy / Server Certificate / Server: Yes / Issuer : openVPN-Cloudy
```

## [8] VPN 사용자 생성 (System > User Manager > Users > +Add)
```
Username : cloudy / Password : <PASSWORD>
Full name : vpnuser-cloudy
Certificate : Click to create a user certificate 체크
  Descriptive name : cloudy-vpnuser
  Certificate authority : openVPN-Cloudy
> Save
>> VPN 접속 계정 + 사용자 개인 인증서 (User Certificate 자동)

결과 : Users 목록에 cloudy (vpnuser-cloudy) 생성
       Certificates 탭에 cloudy-vpnuser (User Certificate) 생성
```

## [9] Client Export 패키지 설치 (System > Package Manager > Available Packages)
```
Search term : openvpn > openvpn-client-export > Install > Confirm
>> 사용자 PC용 OpenVPN 설치 파일(설정+인증서)을 만들어 주는 도구

※ 에러 발생 : Another instance of pfSense-upgrade is running
  원인 : [4]에서 LAN 게이트웨이(10.10.10.1, 실제 없는 장비)를 default gateway로 지정
         -> pfSense가 인터넷으로 못 나감
  해결 : System > Routing > Gateways
         Default gateway IPv4 : LANGW -> WAN_DHCP 변경 > Save > Apply Changes
         (WAN_DHCP = 공유기 192.168.16.1 쪽, 실제 인터넷 연결 경로)
결과 : pfSense-pkg-openvpn-client-export installation successfully completed (Success)
       Dashboard : Version 2.8.1 is available (업데이트 확인 성공)
```

## [10] OpenVPN 서버 설정 (VPN > OpenVPN > Wizards)
```
Authentication Backend : Local User Access
Certificate Authority : openVPN-Cloudy
Server Certificate : openVPN-ServerCloudy
-- Server Setup --
Description : cloudy-vpn
Protocol : UDP on IPv4 only
Interface : WAN            >> 192.168.16.11 로 접속 받음
Local Port : 1194          >> OpenVPN 기본 포트
TLS Authentication / Generate TLS Key : 체크 (기본값)
Cryptographic Settings : 기본값

-- Tunnel Settings --
IPv4 Tunnel Network : 172.16.0.0/24   >> VPN 접속자 가상 IP 대역 (LAN/서버 대역과 겹치면 안됨)
Redirect IPv4 Gateway : 체크          >> 접속자의 모든 트래픽을 터널로
IPv4 Local Network : 192.168.16.0/24  >> VPN으로 접근할 내부 네트워크 (우리 서버들)
Inter-Client Communication : 체크 안함 (접속자 1명)
나머지 기본값 > Next

-- Firewall Rule Configuration --
Firewall Rule : 체크   >> WAN에서 UDP 1194 VPN 접속 허용 규칙 자동 생성
OpenVPN rule : 체크    >> VPN 터널 안 트래픽 허용 규칙 자동 생성
> Next > Finish

결과 : VPN > OpenVPN > Servers
  WAN / UDP4 1194 (TUN) / 172.16.0.0/24
  Mode : Remote Access (SSL/TLS + User Auth)   >> 인증서 + 계정 이중 인증
  Ciphers : AES-256-GCM, AES-128-GCM, CHACHA20-POLY1305, AES-256-CBC
  Digest : SHA256 / D-H : 2048 bits / Description : cloudy-vpn
```

## [11] 클라이언트 설치 파일 받기 (VPN > OpenVPN > Client Export)
```
맨 아래 OpenVPN Clients > cloudy > Current Windows Installers > 64-bit
파일 : openvpn-pfSense-UDP4-1194-cloudy-install-2.6.7-I001-amd64.exe
>> 예전 파일(9/3, 9/4)은 옛 서버 인증서라 사용 불가 -> 새로 받은 파일 사용
```
> 설치 파일(.exe)과 설정(.ovpn)에는 인증서·키가 들어 있으므로 저장소에 올리지 않음

## [12] OpenVPN 설치 (호스트 PC)
```
추가 정보 > 실행 > 예 > Install Now > 드라이버 설치 > Close
※ 기존 OpenVPN 2.6.7 설치돼 있어 Maintenance 화면 표시
  Remove > Continue (기존 삭제) -> 새 설치 파일 다시 실행 > Install Now
※ Remove 후 Configuration Setup 단계에서
  "OpenVPN installation not found, installation aborted" -> Cancel
  -> 설치 파일 다시 실행 (프로그램 새로 설치 + 설정 파일 설치)
```

## [13] VPN 접속 테스트 (호스트 PC)
```
OpenVPN GUI 우클릭 > 연결
사용자 : cloudy / 암호 : <PASSWORD>
UDPv4 link remote: [AF_INET]192.168.16.11:1194     ← pfSense WAN으로 접속
... 172.16.0.2/255.255.255.0 ...                   ← 터널 IP 할당
Initialization Sequence Completed                  ← 연결 완료
```

## [14] 접속 확인
```
- 호스트 PC 로그 : %USERPROFILE%\OpenVPN\log\pfSense-UDP4-1194-cloudy-config.log
    link remote 192.168.16.11:1194 / 172.16.0.2 / Initialization Sequence Completed
- pfSense : Status > System Logs > OpenVPN
    user 'cloudy' authenticated / 192.168.16.148 / 172.16.0.2
※ VPN 연결 후 PC 멈춤 -> 연결 종료 (Redirect Gateway로 모든 트래픽이 pfSense 경유)
```
