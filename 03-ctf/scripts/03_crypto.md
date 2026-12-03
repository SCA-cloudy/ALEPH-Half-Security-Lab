# 03_crypto — XOR 복호화로 관리자 비밀번호 복구 (CyberChef GUI)

> 이 단계는 CLI가 아니라 **CyberChef(웹 GUI)** 로 수행했으므로 명령어 대신 레시피로 기록한다.

## 입력 자료
- 암호문: `earth.local` 본 사이트의 "Previous Messages" 3개 (16진수 hex) — `configs/xor_ciphertexts.txt`
- 키/평문 재료: `testdata.txt` 내용 — `configs/testdata_key.txt`

## CyberChef 레시피
```
Recipe:  From Hex  →  XOR (Key: testdata.txt 내용, UTF-8)
Input :  Previous Messages 의 hex 3개를 각각 넣어 봄
```

## 결과 (3번째 메시지)
```
Output: earthclimatechangebad4humansearthclimatechangebad4humans... (무한 반복)
```

## 판단 (핵심 역발상)
- 처음엔 `testdata.txt` 를 **키**로 보고 복호화했으나, 세 번째 메시지에서만 특정 문자열이 **반복**되어 나옴.
- 관계가 거꾸로였다 → `testdata.txt` 는 키가 아니라 **평문**이고, 세 번째 메시지는 그 평문을 실제 키로 암호화한 테스트 결과물.
- XOR 성질(`암호문 ⊕ 평문 = 키`)에 따라 이 연산이 곧 **키 복구**가 됨.
- 복구된 키 = 관리자 비밀번호: `earthclimatechangebad4humans`

## 확보한 자격증명
| 항목 | 값 | 출처 |
|------|-----|------|
| Username | `terra` | testingnotes.txt |
| Password | `earthclimatechangebad4humans` | XOR 복호화 |

## 성공 화면

![CyberChef XOR 키 복구 성공 - earthclimatechangebad4humans 반복 출력](../images/00_cyberchef_xor_success.jpg)
