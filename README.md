# Half Security Lab

하나의 가상 네트워크 토폴로지 안에서 **네트워크 구성(GNS3)**, **보안관제 서버 구축·연결**, **CTF 풀이**까지 직접 설계하고 검증한 실습 프로젝트입니다.

- 작성자 : 변준혁
- 실습 기간 : 2026. 09. 22 ~ 2026. 10. 02
- 통합 보고서 : [reports/Half_Security_Lab.pdf](reports/Half_Security_Lab.pdf)

![topology](docs/topology.png)

## 구성

| 파트 | 내용 | 상태 |
|---|---|---|
| [01-gns3](01-gns3/) | GNS3 토폴로지 구성 · VLAN · OSPF · ASAv Extended ACL 5개 규칙 | ✅ |
| [02-server-build](02-server-build/) | 서버 8대(DNS, web-db, Wazuh, OSSEC, Zabbix, PMM, Snort, pfSense) + LogAnalyzer 구축 및 연결 검증 | ✅ |
| [03-ctf](03-ctf/) | CTF(Earth.ova) 풀이 — 정찰·암호해독·RCE·필터 우회·권한 상승 | ✅ |

## 사용 기술

`GNS3` `Cisco IOS / ASAv` `VLAN` `OSPF` `VirtualBox` `Ubuntu Server 24.04` `bind9` `Apache2` `MariaDB` `PHP`
`rsyslog` `LogAnalyzer` `Wazuh` `OSSEC` `Zabbix` `PMM` `Docker` `Snort 3` `pfSense` `OpenVPN` `Kali Linux` `nmap`

## 폴더 구조

```
.
├── 01-gns3/            # GNS3 토폴로지 · VLAN/OSPF · ASAv Extended ACL 5개 규칙
│   ├── configs/         #   장비별 최종 설정 (R1~R3, NIP, ESW1~3, ASAv-FW, VPCS)
│   ├── scripts/         #   단계별 실제 입력 명령 기록
│   ├── images/          #   검증 캡처 (토폴로지, VLAN, OSPF, ACL 테스트, hitcnt)
│   └── reports/         #   GNS3 파트 보고서 (요약본, 상세본)
├── 02-server-build/     # 서버 구축 및 연결
│   ├── configs/         #   실제 설정 파일 (민감정보 마스킹)
│   ├── scripts/         #   서버별 실행 명령어 기록
│   ├── images/          #   검증 캡처
│   ├── web/             #   web-db에 배포한 사이트
│   └── reports/         #   서버 파트 보고서 (요약본, 보완본)
├── 03-ctf/              # CTF(Earth.ova) 풀이 — 판단 과정 중심 Write-up
│   ├── configs/          #   암호문·트리거 경로 등 CTF 자체 자료
│   ├── scripts/          #   단계별(정찰~권한상승) 명령 기록
│   ├── images/           #   단계별 증거 캡처
│   └── reports/          #   CTF 파트 보고서
├── reports/             # 통합 보고서 PDF (3파트 전체)
└── docs/topology.png
```

> 비밀번호, 에이전트 인증 키 등 민감 정보는 모두 제외하거나 `<PASSWORD>` 형태로 가렸습니다. VM 이미지(OVA)는 저장소에 올리지 않고 별도 보관합니다. CTF(03-ctf) 파트에 등장하는 자격증명과 플래그는 학습용 취약 VM(Earth.ova) 자체의 고정값이며, 실제 개인 계정 정보가 아닙니다.
