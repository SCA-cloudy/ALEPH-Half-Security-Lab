# 01-gns3 — GNS3 토폴로지 구성 + ASAv Extended ACL 5개 규칙

VLAN · OSPF 동적 라우팅 · ASAv 방화벽 ACL을 GNS3 위에서 직접 구성하고, ping / telnet / ACL hitcnt 로 동작을 검증한 실습입니다.

## 1. 목표

- 내부망(192.168.0.0/16)과 외부망(10.10.10.0/24)을 나누고, 스위치 VLAN(10/20/30) 및 `/26` 서브네팅을 구성
- R1·R2·R3·NIP·ASAv 를 OSPF Area 0 으로 연결해 전 구간 통신 확보
- ASAv 의 inside / dmz / outside 인터페이스에 **Extended ACL 5개 규칙**을 설계·적용하고 효과를 증명

## 2. 환경

| 구분 | 내용 |
|---|---|
| 시뮬레이터 | GNS3 |
| 라우터 | R1, R2, R3, NIP — Dynamips IOS Router |
| 방화벽 | ASAv-FW — Cisco ASAv (inside=100, dmz=50, outside=0) |
| 스위치 | ESW1~3 — Router + NM-16ESW 모듈 (L2 포트는 `f1/x`) |
| 호스트 | DNS, HIDS-OSSEC, NMS-Zabbix, Web-DB, PMM, WAZUH, pfSense, PC7, CTF, OWASP, Kali-attacker, Attacker-A~D |
| 호스트 종류 | 전부 **VPCS** (이름·아이콘만 변경, 실제 서버가 아님) |
| 접속 | 각 노드 콘솔(PuTTY), 라우터 간 telnet |

### 토폴로지

![최종 토폴로지](images/02_topology_final.jpg)

초기 설계안: [images/01_topology_design_plan.jpg](images/01_topology_design_plan.jpg)

### IP 설계

| 구간 | 대역 | 장비 / 호스트 |
|---|---|---|
| 내부 서버망 (Switch1/2) | 192.168.10.0/24 | DNS .1, HIDS-OSSEC .2, NMS-Zabbix .3, Web-DB .4, PMM .5, WAZUH .6 / GW = R1 f0/0 `.254` |
| 내부 PC망 (Switch3) | 192.168.20.0/24 | pfSense .1, PC7 .2, CTF .3, OWASP .4 / GW = R2 f0/0 `.254` |
| R1 ↔ ASAv (inside) | 192.168.1.0/24 | R1 .1, ASAv gi0/0 .2 |
| R2 ↔ ASAv (dmz) | 192.168.2.0/24 | R2 .1, ASAv gi0/1 .2 |
| ASAv ↔ NIP (outside) | 192.168.3.0/24 | ASAv gi0/2 .1, NIP f0/1 .2 |
| VLAN10 Network | 10.10.10.0/26 | GW R3 f0/1.10 `.60` / Kali .1, Attacker-A .2 |
| VLAN20 System | 10.10.10.64/26 | GW R3 f0/1.20 `.120` / Attacker-C .71 |
| VLAN30 Pentest | 10.10.10.128/26 | GW R3 f0/1.30 `.180` / Attacker-B .131, Attacker-D .132 |
| NIP ↔ R3 | 10.10.10.192/26 | NIP s0/0 .201, R3 s0/0 .202 |

## 3. 진행 단계

각 단계의 **실제 입력 명령(출력은 주석)** 은 `scripts/`, **최종 설정값**은 `configs/` 에 있습니다.

| 단계 | 내용 | 파일 |
|---|---|---|
| 1 | VPCS IP 설정 | [scripts/01_vpcs_ip.txt](scripts/01_vpcs_ip.txt), [configs/vpcs.txt](configs/vpcs.txt) |
| 2 | 스위치 VLAN / 트렁크 / 액세스 포트 | [scripts/02_switch_vlan.txt](scripts/02_switch_vlan.txt), [configs/ESW1~3.txt](configs/) |
| 3 | 라우터 인터페이스 · OSPF · vty | [scripts/03_router_interfaces_ospf.txt](scripts/03_router_interfaces_ospf.txt), [configs/R1~R3, NIP](configs/) |
| 4 | ASAv 인터페이스 · 보안레벨 · OSPF | [scripts/04_asav_interfaces_ospf.txt](scripts/04_asav_interfaces_ospf.txt), [configs/ASAv-FW.txt](configs/ASAv-FW.txt) |
| 5 | 임시 `permit icmp any any` 로 연결성 검증 후 삭제 | [scripts/05_baseline_permit_icmp.txt](scripts/05_baseline_permit_icmp.txt) |
| 6 | Extended ACL 5개 규칙 적용 | [scripts/06_acl_5rules_apply.txt](scripts/06_acl_5rules_apply.txt) |
| 7 | 규칙별 테스트 + hitcnt | [scripts/07_acl_tests.txt](scripts/07_acl_tests.txt) |

### 3-1. VLAN 구성

NM-16ESW 는 `f0/x` 가 라우터 전용 L3 포트이고 `f1/x` 가 실제 L2 스위치 포트입니다. VLAN 확인은 `show vlan` 이 아니라 `show vlan-switch` 를 씁니다.

<details>
<summary>ESW1 설정 명령 (ESW2·ESW3 는 scripts/02 참고)</summary>

```
ESW1(config)#vlan 10
ESW1(config-vlan)#name Network
ESW1(config-vlan)#exit
ESW1(config)#vlan 20
ESW1(config-vlan)#name System
ESW1(config-vlan)#exit
ESW1(config)#vlan 30
ESW1(config-vlan)#name Pentest
ESW1(config-vlan)#exit

ESW1(config)#int f1/0
ESW1(config-if)#switchport mode trunk
ESW1(config-if)#exit
ESW1(config)#int f1/1
ESW1(config-if)#switchport mode trunk
ESW1(config-if)#exit
ESW1(config)#int f1/2
ESW1(config-if)#switchport mode access
ESW1(config-if)#switchport access vlan 10
```
</details>

![show vlan-switch](images/03_vlan_show_vlan_switch.jpg)

### 3-2. OSPF 라우팅

모든 라우터와 ASAv 를 Area 0 한 영역으로 구성했습니다. `/26` 은 와일드카드 `0.0.0.63`, `/24` 는 `0.0.0.255` 입니다(ASAv 는 일반 서브넷 마스크 사용).

<details>
<summary>R3 (router-on-a-stick + OSPF) 설정</summary>

```
R3(config)#int s0/0
R3(config-if)#ip addr 10.10.10.202 255.255.255.192
R3(config-if)#no shutdown
R3(config-if)#exit
R3(config)#int f0/1
R3(config-if)#no shutdown
R3(config-if)#exit
R3(config)#int f0/1.10
R3(config-subif)#encapsulation dot1q 10
R3(config-subif)#ip address 10.10.10.60 255.255.255.192
R3(config-subif)#exit
R3(config)#int f0/1.20
R3(config-subif)#encapsulation dot1q 20
R3(config-subif)#ip address 10.10.10.120 255.255.255.192
R3(config-subif)#exit
R3(config)#int f0/1.30
R3(config-subif)#encapsulation dot1q 30
R3(config-subif)#ip address 10.10.10.180 255.255.255.192
R3(config-subif)#exit

R3(config)#router ospf 1
R3(config-router)#network 10.10.10.0 0.0.0.63 area 0
R3(config-router)#network 10.10.10.64  0.0.0.63 area 0
R3(config-router)#network 10.10.10.128 0.0.0.63 area 0
R3(config-router)#network 10.10.10.192 0.0.0.63 area 0
```
</details>

<details>
<summary>ASAv 인터페이스 / OSPF 설정</summary>

```
ciscoasa(config)# int gi 0/0
ciscoasa(config-if)# ip address 192.168.1.2 255.255.255.0
ciscoasa(config-if)# no shutdown
ciscoasa(config-if)# nameif inside
ciscoasa(config-if)# exit
ciscoasa(config)# int gi 0/1
ciscoasa(config-if)# ip address 192.168.2.2 255.255.255.0
ciscoasa(config-if)# no shutdown
ciscoasa(config-if)# nameif dmz
ciscoasa(config-if)# security-level 50
ciscoasa(config-if)# exit
ciscoasa(config)# int gi 0/2
ciscoasa(config-if)# ip address 192.168.3.1 255.255.255.0
ciscoasa(config-if)# no shutdown
ciscoasa(config-if)# nameif outside
ciscoasa(config-if)# exit

ciscoasa(config)# router ospf 1
ciscoasa(config-router)# network 192.168.1.0 255.255.255.0 area 0
ciscoasa(config-router)# network 192.168.2.0 255.255.255.0 area 0
ciscoasa(config-router)# network 192.168.3.0 255.255.255.0 area 0
ciscoasa(config-router)# log-adj-changes
ciscoasa(config-router)# exit
```
</details>

ASAv 라우팅 테이블에서 외부망 4개 대역과 내부망 2개 대역이 OSPF(`O`)로 학습된 것을 확인했습니다.

![ASAv 라우팅 테이블](images/04_asav_route_ospf.jpg)
![ASAv → NIP ping](images/05_asav_ping_nip.jpg)

### 3-3. ACL 적용 전 연결성 검증

세 인터페이스에 임시로 `permit icmp any any` 를 걸고 DNS 에서 전 구간 ping 후, 해당 규칙을 삭제하고 5개 규칙으로 교체했습니다. (초반 1~2회 timeout 은 VPCS 의 ARP 해석 지연)

![임시 ACL](images/06_baseline_permit_icmp_acl.jpg)
![전 구간 ping](images/07_baseline_ping_test_dns.jpg)

## 4. Extended ACL 5개 규칙

| # | 인터페이스 | 프로토콜 | Source → Destination | 의도 |
|---|---|---|---|---|
| 1 | inside | ICMP | DNS(192.168.10.1) → Attacker-A(10.10.10.2) | 내부 서버 → 외부 공격자 ping 차단 |
| 2 | outside | TCP/23 | R3(10.10.10.202) → R1(192.168.1.1) | 외부 → 내부 라우터 telnet **허용** (저→고 기본 차단 예외) |
| 3 | dmz | TCP/23 | R2(192.168.2.1) → R3(10.10.10.202) | DMZ → 외부 라우터 telnet 차단 |
| 4 | outside | ICMP | Attacker-A(10.10.10.2) → pfSense(192.168.20.1) | 외부 공격자 → 내부 PC망 ping 차단 |
| 5 | inside | ICMP | DNS(192.168.10.1) → R2 dmz IF(192.168.2.1) | 내부 서버 → DMZ 라우터 인터페이스 ping 차단 |

<details>
<summary>적용한 ACL 전체</summary>

```
access-list INSIDE-IN extended deny icmp host 192.168.10.1 host 10.10.10.2
access-list INSIDE-IN extended deny icmp host 192.168.10.1 host 192.168.2.1
access-list INSIDE-IN extended permit ip any any
access-group INSIDE-IN in interface inside

access-list DMZ-IN extended deny tcp host 192.168.2.1 host 10.10.10.202 eq 23
access-list DMZ-IN extended permit ip any any
access-group DMZ-IN in interface dmz

access-list OUTSIDE-IN extended permit tcp host 10.10.10.202 host 192.168.1.1 eq 23
access-list OUTSIDE-IN extended deny icmp host 10.10.10.2 host 192.168.20.1
access-list OUTSIDE-IN extended permit icmp any any
access-group OUTSIDE-IN in interface outside
```
</details>

> **TCP 규칙을 라우터 telnet 으로 검증한 이유**: VPCS 는 실제 서비스를 띄우지 않아 `ping -P tcp -p <port>` 결과가 차단 여부와 무관하게 비슷한 timeout 으로 나왔습니다(차단 대상과 규칙 없는 대상을 비교해 확인). 그래서 TCP 규칙은 `line vty` 를 설정한 라우터 간 telnet 으로, ICMP 규칙은 VPCS ping 으로 검증했습니다.

## 5. 결과

hitcnt 는 테스트 전 전부 0, 테스트 후 모든 규칙 라인이 증가했습니다.

| 규칙 | 결과 | hitcnt (후) |
|---|---|---|
| Rule 1 | DNS→Attacker-A 5/5 timeout, HIDS-OSSEC→Attacker-A 정상 | INSIDE-IN line1 = 5 |
| Rule 5 | DNS→192.168.2.1 5/5 timeout, 같은 세션 DNS→PC7 정상 | INSIDE-IN line2 = 5 |
| Rule 3 | R2→R3 telnet `Connection refused by remote host` | DMZ-IN line1 = 1 |
| Rule 2 | R3→R1 telnet 로그인 프롬프트 도달, NIP→R1 은 timeout | OUTSIDE-IN line1 = 2 |
| Rule 4 | Attacker-A→pfSense 5/5 timeout, Attacker-C→pfSense 정상 | OUTSIDE-IN line2 = 8 |

![hitcnt 전/후](images/10_acl_hitcnt_before_after.jpg)

| Rule 1 | Rule 2 |
|---|---|
| ![r1](images/11_rule1_dns_to_attackerA_icmp_deny.jpg) | ![r2](images/12_rule2_r3_to_r1_telnet_permit.jpg) |

| Rule 3 | Rule 4 |
|---|---|
| ![r3](images/13_rule3_r2_to_r3_telnet_deny.jpg) | ![r4](images/14_rule4_attackerA_to_pfsense_icmp_deny.jpg) |

Rule 5

![r5](images/15_rule5_dns_to_r2_icmp_deny.jpg)

ACL 적용 전/후 telnet 비교 (전: R3→R1 timeout / 후: R3→R1 허용, R2→R3 차단)

![telnet 전](images/08_telnet_before_acl.jpg)
![telnet 후](images/09_telnet_after_acl.jpg)

## 6. 트러블슈팅

| 증상 | 원인 | 해결 |
|---|---|---|
| R1 f0/0 의 IP 가 `.10`, R2 f0/0 가 `.20.10` 으로 설정됨 → 호스트가 게이트웨이(.254)에 닿지 않음 | IP 입력 실수 | `no ip addr ...` 후 `.254` 로 재설정 |
| R1 f0/1 에 `192.168.10.1/24` 입력 후 `no ip address` 가 `Invalid address` | f0/0 과 서브넷이 겹쳐 처음부터 적용 안 됨 | 올바른 `192.168.1.1/24` 로 직접 설정 (※ 이 정정 명령은 원본 로그에 없음) |
| VPCS `not same subnet` | Attacker-B(.131)에 VLAN20 대역 GW(10.10.10.100)를 지정 | VLAN30 GW `10.10.10.180` 사용 |
| `/26` 마스크를 `255.255.255.64` 로 입력 | CIDR→마스크 변환 착오 | `/26 = 255.255.255.192` |
| `show vlan` → `Ambiguous command`, `show vlans` → `No Virtual LANs configured` | NM-16ESW 는 스위치 VLAN DB 를 이 명령으로 못 봄 | `show vlan-switch` 사용 |
| ESW1 f1/1 이 설정은 맞는데 `not-trunking`, `show cdp neighbors` 로 배선도 정상 | Dynamips/NM-16ESW 에뮬레이션 상태 이상 | 인터페이스 토글이 아니라 GNS3 노드 **정지 → 시작** 후 ping 정상 |
| 구간별 ping 은 모두 되는데 DNS→Attacker-D 만 timeout | ASA 는 ICMP 를 기본으로 상태 추적하지 않아 echo reply(저→고)가 차단됨 | `policy-map global_policy` → `class inspection_default` → `inspect icmp` 로 해결 가능하다고 안내받았고, 실제 검증은 `permit icmp any any` ACL 로 진행 (※ `inspect icmp` 를 실제 입력했는지는 원본 로그에 없음) |
| ASAv 자신의 outside IP(192.168.3.1) 로 ping 이 안 됨 (ACL 은 permit) | 장비 **자신**을 향한 트래픽은 `access-group` 이 아니라 `icmp permit/deny` 가 제어 | 통과 트래픽(through-the-box)과 장비 자체 트래픽(to-the-box)을 구분해 테스트 대상을 NIP(192.168.3.2) 등으로 변경 |
| VPCS TCP ping 으로 ACL 검증이 불가 | VPCS 는 listening 서비스가 없어 차단/무응답 구분 불가 | 라우터 vty telnet 으로 TCP 규칙 검증 |
| `Connection refused` 가 ACL 때문인지 모호 | refused / timed out 만으로는 원인 구분이 어려움 | `show access-list` hitcnt 증가(DMZ-IN line1: 0→1)로 확인 |

## 7. 기록이 없어 채우지 못한 부분

이 대화에 원본이 남아있지 않아 **작성하지 않았거나 주석으로만 표시한** 항목입니다.

- R1 f0/1 을 `192.168.1.1/24` 로 정정한 명령의 원본 입력 로그
- 라우터(R1~R3, NIP)의 `show ip route` / `show ip ospf neighbor` / `show ip int brief` 출력 (ASAv 라우팅 테이블 캡처만 있음)
- 트렁크 확인(`show int fa1/x trunk`), `show cdp neighbors` 출력 원문
- `write memory` / `copy run start` 실행 여부 (저장 명령 기록 없음) 와 VPCS `save` (pfSense 외에는 기록 없음)
- `inspect icmp`(policy-map global_policy) 입력 원문 및 최종 유지 여부
- 가상 장비 이미지(IOS / ASAv) 종류·버전 (이 대화에 언급 없음)
- 캡처의 터미널 제목 `cloudy@webspmmc` 는 GNS3 접속 호스트/계정명입니다 — 공개 레포라면 가릴지 판단 필요 (비밀번호·토큰·공인 IP 는 어떤 캡처에도 보이지 않음)

원본 로그의 `line vty` 비밀번호는 모두 `<PASSWORD>` 로 가렸습니다.

## 8. 폴더 구성

```
01-gns3/
├── README.md
├── configs/    # 장비별 최종 설정
├── scripts/    # 단계별 실제 입력 명령 (출력은 주석)
├── images/     # 검증 캡처 (01_xxx.jpg ...)
└── reports/    # GNS3_ACL_Report.pdf(제출용 3p), GNS3_Lab_Detail_Report.pdf(상세)
```
