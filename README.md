# FPGA DRIFT - 4인 VGA 카메라 기반 레이싱 게임 프로젝트

---

## 📜 목차

1. [**프로젝트 개요**](#-프로젝트-개요)
2. [**사용 기술 및 환경**](#-사용-기술-및-환경)
3. [**System Architecture**](#-system-architecture)
4. [**Game Process**](#-game-process)
5. [**Communication**](#-communication)
6. [**트러블슈팅 및 고찰**](#-트러블슈팅-및-고찰)

---

## 🚀 프로젝트 개요

본 프로젝트는 **OV7670 카메라 모듈**과 **VGA 출력**을 활용하여 4인 멀티플레이어 레이싱 게임을 FPGA 상에서 구현한 것입니다. 카트라이더 스타일의 게임을 HW 기반으로 직접 설계하였습니다.

- **설계 목표**: 카메라 입력 기반 실시간 게임 환경 구축
- **게임 로직**: HW 기반 Game Logic 처리 및 그래픽 렌더링
- **시스템 통합**: 서버 통신 + VGA 출력 통합 시스템 구현
- **최종 구현**: 4대의 FPGA(Basys3)를 Python 서버로 연결하여 멀티플레이어 레이싱 게임 구현

---

## 🔨 사용 기술 및 환경

- **하드웨어**: Digilent Basys3 (Xilinx Artix-7 FPGA) 4대, OV7670 카메라 모듈
- **설계 언어**: SystemVerilog
- **서버 개발**: Python
- **개발 도구**: Xilinx Vivado, Visual Studio Code
- **통신 프로토콜**: UART (115200 baud rate), TCP Socket

---

## 🔧 System Architecture

### 1. 전체 시스템 블록 다이어그램
<img width="1004" height="481" alt="image" src="https://github.com/user-attachments/assets/2e54bcdd-7200-444e-b687-19a8c66d5ab1" />



### 2. 주요 모듈 설명

| 모듈 | 설명 |
|:---|:---|
| **OV7670 Controller** | Camera 초기 설정(SCCB) 및 영상 데이터 수신 |
| **VGA Decoder** | RGB 데이터를 내부 RGB 픽셀 스트림으로 변환 |
| **Game Logic** | Kart 움직임, Enemy/Item 처리 등 게임 상태 업데이트 |
| **UART INTF** | Server ↔ FPGA 간 게임 데이터 송수신 |
| **ROM GROUP** | 맵/캐릭터/아이템 등 고정 그래픽 리소스 저장 |
| **RENDER GROUP** | Game Logic과 ROM 데이터 활용 최종 화면 픽셀 생성 |
| **SPARKLE FILTER** | RGB 필터 효과 (아이템, 랭킹 이펙트) |
| **PIXEL MIXER** | 렌더링 결과와 필터 결과 조합해 최종 출력 |

---

## 🎮 Game Process

### 1. 카트 제어 (Color Tracker & Grid Mapper)

**Color Tracker**
- 카메라에 찍힌 **빨간색 영역**을 감지하고 그 중심을 반환
- 픽셀 수가 일정 크기 이하면 감지하지 않아 노이즈 방지
- 한 frame마다 최소/최대 X, Y 좌표 기준으로 중심 계산

**Grid Mapper**
- 계산된 중심 위치가 화면의 어느 영역(9분할)인지 체크
- 해당 영역에 따라 카트 제어 신호(상/하/좌/우/대각선) 생성

### 2. 아이템 시스템

| 아이템 | Game Logic 효과 | Display 효과 |
|:---|:---|:---|
| **ICE** 🧊 | 이동 속도 감소 (3→1), 일정 시간 가속 불가 | 화면 전체 "차갑고 푸른" 색감 |
| **THUNDER** ⚡ | 일시적 STUN 효과 (이동속도 0) | R+G 증가, 번쩍이는 충격효과 |
| **DEVIL** 😈 | 조작/이동 반전 (상↔하, 좌↔우) | 화면 전체 "붉고 보라색" 색감 |

**아이템 상태 머신**: `IDLE` → `ACTIVE` → `DEACTIVATE` → `RESPAWN` (10초 후 재생성)

### 3. 랭킹 시스템

완주 순위에 따라 금/은/동 가루 Sparkle 효과 적용
- 🥇 1st: 금 가루
- 🥈 2nd: 은 가루  
- 🥉 3rd: 동 가루

---

## 📡 Communication

### 1. 통신 구조
<img width="830" height="444" alt="image" src="https://github.com/user-attachments/assets/c5edc8c9-df66-487e-8e4e-8ceb0c75b180" />


### 2. UART 통신 패킷 (7 Bytes)

| Byte | 내용 |
|:---:|:---|
| 0 | Header (AA: 내 정보, B1~3: 상대방, 55: 게임 시작, C0: 랭킹) |
| 1-2 | X 좌표 (상위/하위 비트) |
| 3-4 | Y 좌표 (상위/하위 비트) |
| 5 | Info (바퀴 수, 맵 절반 통과, 카트 색깔, 방향) |
| 6 | Status (0x00: 일반, 0x01: 번개, 0x02: 얼음, 0x03: 악마, 0x0F: 완주) |

**통신 설정**: Baud Rate 115200, TCP Socket (신뢰성 우선, ACK 사용)

---

## 🛠 트러블슈팅 및 고찰

### 1. 하드웨어 리소스 관리

**문제**: Logo, Kart, Game over 등의 BRAM 하드웨어 리소스가 점점 늘어나 다른 요소를 추가하기 어려워진 문제 발생

**해결**: 이미지 mem에서 데이터를 읽어오는 방식을 나누어 **LUT와 BRAM을 적절히 분배**하여 제한된 하드웨어 리소스 관리
- BRAM: 72% → 68% → **56%** 로 최적화

### 2. Timing Violation (Negative Slack)

**문제**: Worst Negative Slack (WNS): -1.178 ns 발생, Logic Levels 15단계로 인한 타이밍 위반

**해결**: 
1. **3단계 파이프라인으로 분리**: 거리 계산 → 스파클 활성화 판정 → 최종 색상 출력
2. **Stage 0 추가**: 모든 Renderer 출력을 먼저 레지스터에 저장
3. **Control 신호 레지스터화**: is_kart, is_item 등 플래그 신호 레지스터화

**결과**: Logic Levels 15 → 5~7로 감소, WNS: **+0.814 ns** (타이밍 충족)

### 3. 느낀 점

1. **HW, SW 통합의 복잡함과 중요성 체감**
   - OV7670, SCCB, RGB Controller, UART통신, Python 서버, VGA 출력을 아우르는 시스템 통합 프로젝트

2. **Slack Time 음수 문제를 파이프라인으로 극복한 경험**
   - 기존 모듈은 하나의 클럭 사이클 내에서 처리되어 연산 비중이 높았음
   - 파이프라인 구조로 분리하여 각 단계별로 연산량 분산

3. **코드 관리의 어려움**
   - 병렬적 디버깅 및 파일 관리의 어려움을 느낌

---

## 👥 팀원 소개

| 이름 | 역할 |
|:---:|:---|
| **이선호** | SCCB 모듈 구현, Color Tracking 기반 Kart 제어 신호 생성, 그래픽 렌더링 처리 담당 |
| **강승훈** | Sparkle 필터 설계, 랭킹 로직 구현, 파이프라인 및 메모리 최적화 |
| **김철종** | 아이템/게임 로직 구현, Kart 움직임 제어 및 상태 관리, RGB 필터링 |
| **허현강** | 팀장, Python 서버 구축, UART 프로토콜 설계, 전체 카트 게임 시스템 아키텍처 설계 |

---

## 📺 동작 영상

> **[251205 VGA Project FPGA Drift 동작영상 보러가기](https://youtu.be/B3o3VUsi1nQ)**

---

- **Team**: 13팀 (하만 2기)
- **Author**: 허현강
