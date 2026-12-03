#!/usr/bin/env bash
# ============================================================
# 02_enum.sh  —  웹 열거 (가상 호스트 단서 수집)
# ============================================================

# [1] 테스트 서브도메인의 robots.txt 확인 (허술할 것으로 판단해 우선 조사)
curl -k https://terratest.earth.local/robots.txt
#  결과:
#   Disallow: /testingnotes.*
#  → robots.txt가 구체적 파일 하나를 지목 (숨기려다 위치를 노출)

# [2] 지목된 노트 파일 확인
curl -k https://terratest.earth.local/testingnotes.txt
#  결과(핵심):
#   *Using XOR encryption as the algorithm ...
#   *testdata.txt was used to test encryption.
#   *terra used as username for admin portal.
#  → 암호방식 = XOR,  암호화 재료 = testdata.txt,  관리자 계정 = terra

# [3] 암호화에 쓰인 재료 파일 확보 (XOR 평문/키 재료)
curl -k https://terratest.earth.local/testdata.txt
#  결과:
#   According to radiometric dating estimation and other evidence,
#   Earth formed over 4.5 billion years ago. ...  (지구 위키 텍스트)

# [4] earth.local 본 사이트에서 관리자 경로 디렉터리 열거
gobuster dir -u https://earth.local/ -w /usr/share/wordlists/dirb/common.txt -k -x txt,html
#  결과(핵심):
#   admin   (Status: 301) [--> /admin/]
#  → 관리자 포털 /admin/ 발견
