# Mission 4-3 · 컴퓨터가 알아서 자기 상태를 점검하게 만들기

서버에서 도는 애플리케이션이 밤사이 멈추거나 자원이 모자라도 모르고 지나가지 않게, 셸 스크립트 하나가 매분 상태를 점검하고 기록하도록 만들었습니다. 서비스가 멈췄으면 종료 코드(프로그램이 끝나며 남기는 숫자) 1로 끝나고, 위험한 징후만 있으면 경고를 남기고 계속 갑니다.

## 한눈에 보기

| 항목 | 내용 |
| --- | --- |
| 만든 것 | 관제 스크립트 [`monitor.sh`](bin/monitor.sh), 요약 리포트 [`report.sh`](bin/report.sh), 보존 정책 [`archive.sh`](bin/archive.sh) |
| 사용 기술 | Bash, cron(예약 실행), `pgrep`, `ss`, `df`, `/proc`, UFW(우분투 방화벽) |
| 확인한 환경 | Ubuntu 22.04.5 LTS Docker 컨테이너, x86_64, CPU 코어 4개 |
| 필수 요구사항 | 산출물 2건, 기능 요구 사항, 증거 자료, 제약 사항을 모두 충족 |
| 보너스 과제 | 2개 중 2개 완료 (요약 리포트, 시간 기준 보존 정책) |
| 결과 링크 | [수행 내역서](docs/worklog.md), [상태별 결과](#상태마다-달라지는-결과), [보너스 출력](#보너스) |

## 둘러보는 순서

위에서부터 차례로 보면 점검 흐름에서 로그 관리까지 이어집니다. 점검 대상 프로그램은 저장소에 없어서, 정상 상태와 부하 시험은 실습 서버에서 남긴 출력이 증거입니다.

| # | 볼 것 | 핵심 |
| --- | --- | --- |
| 1 | [점검 흐름](#목표-1-상태를-수집하고-로그로-남기는-흐름) | cron이 매분 스크립트를 부릅니다. 프로세스, 포트, 방화벽, 사용률을 보고 로그 한 줄을 남깁니다. |
| 2 | [상태별 결과](#상태마다-달라지는-결과) | 앱이 꺼지면 종료 코드 1로 끝나고, 방화벽이 꺼지거나 CPU가 높으면 경고만 남기고 0으로 끝납니다. |
| 3 | [자동 실행 확인](#목표-3-스케줄-실행으로-주기화하는-방법과-확인-방법) | cron 실행 기록과 시각이 같은 로그 줄은 cron이 쓴 것이고, 기록에 없는 줄은 손으로 돌린 시험입니다. |
| 4 | [명령 선택](#명령과-방식을-고른-이유) | 이름으로만 찾으면 이 프로그램은 0건입니다. 포트에 직접 접속해 보는 시험은 프로그램의 접속 대기 자리를 채워 버렸습니다. |
| 5 | [용량 관리](#로그-용량-관리-방식-스크립트-안의-rotate_log) | 한 줄을 쓰기 전에 크기를 보고, 10MB를 넘기 전에 번호 파일로 넘겨 10개만 남깁니다. |
| 6 | [권한](#목표-5-소유자와-실행-계정이-다를-때의-권한-조건) | 고치는 계정과 돌리는 계정을 나눠, 돌리는 계정은 스크립트 파일을 못 고칩니다. 다만 폴더 이름을 바꿀 수 있는 틈은 남습니다. |
| 7 | [보너스](#보너스) | 쌓인 로그를 평균, 최대, 최소로 요약하고, 오래된 로그는 압축해 옮긴 뒤 지웁니다. |

### 짧은 시연

Docker가 있는 컴퓨터에서 저장소 폴더를 터미널로 열고 한 줄씩 입력합니다. 점검 대상 프로그램 없이 되는 부분만 보여 줍니다.

```bash
docker run --rm -it -v "${PWD}:/repo:ro" ubuntu:22.04 bash
mkdir -p /var/log/agent-app; bash /repo/bin/monitor.sh; echo "exit $?"
cat /var/log/agent-app/monitor-warn.log
grep '^\[2026-12-23 .*\] PID:' /repo/docs/worklog.md | sort -u > /var/log/agent-app/monitor.log
bash /repo/bin/report.sh "2026-12-23 19:20" "2026-12-23 19:38:01"
exit
```

- 첫째 줄: 저장소를 읽기 전용으로 붙인 새 Ubuntu 컨테이너를 엽니다. `--rm`이라 `exit`로 나오면 지워집니다.
- 둘째 줄: `[ERROR] health check failed: process 'agent-app-linux-x86' is not running`과 `exit 1`이 나옵니다. 점검 대상이 없어 첫 점검에서 실패로 끝납니다.
- 셋째 줄: 같은 `[ERROR]` 문구가 시각(컨테이너의 UTC)과 함께 경고 파일에 남아 있습니다.
- 넷째, 다섯째 줄: 수행 내역서의 로그 줄로 연습용 로그를 만들고 리포트를 돌립니다. `CPU       12.2     30.3      2.5` 줄이 있는 표가 나오고, [보너스 1](#보너스-1-요약-리포트)의 기록과 같은 값입니다.

2026-12-24(한국 시각)에 저장소를 새로 복제해 확인했습니다(Docker 29.10.1, `ubuntu:22.04`의 Ubuntu 22.04.5 LTS, bash 5.1.16). ARM 컴퓨터에서는 프로그램 이름이 `agent-app-linux-arm64`로 나옵니다. Windows의 Git은 줄바꿈을 바꿔 받아 스크립트가 문법 오류를 낼 수 있으므로 `git clone -c core.autocrlf=false https://github.com/Pikachu141695/Mission4-3`로 받습니다.

## 요구사항 달성표

과제에 적힌 요구사항을 순서대로 옮기고, 실제 출력과 확인할 곳을 붙였습니다. 출력은 모두 실제 실행 결과입니다. O는 충족, △는 일부 충족, X는 하지 않은 것입니다.

### 최종 결과물과 증거 자료

증거 자료 가운데 기능과 겹치는 항목은 아래 기능 요구 사항 표의 같은 줄에서 확인합니다.

| 요구사항 | 달성 | 실제 결과 | 확인할 곳 |
| --- | --- | --- | --- |
| 산출물 1: 점검, 자원 수집, 임계 경고, 로그 누적, 용량 관리를 한 파일에 담은 셸 스크립트 | O | `bin/monitor.sh` 하나. 서버에 배치한 파일과 해시가 같음 | [코드](bin/monitor.sh), [기록](docs/worklog.md#18-원상-복구-확인) |
| 산출물 2: 수행 내역서 (확인 명령어와 결과, cron 등록, 로그 누적) | O | 0번부터 18번까지 항목별 명령과 출력 | [증거 위치](docs/worklog.md#미션이-요구한-증거의-위치) |
| 정상, 앱 종료, 방화벽 비활성, CPU 부하에서 종료 코드와 콘솔이 달라진 결과 | O | 종료 코드는 차례로 0, 1, 0, 0이고 콘솔 줄이 다름 | [표와 출력](#상태마다-달라지는-결과) |
| GitHub 저장소, Markdown 문서, 출력은 텍스트, 키와 비밀번호 없음 | O | 출력은 코드 블록의 원문이고, 키 파일과 비밀번호는 없음 | [내역서](docs/worklog.md), [코드](bin/monitor.sh) |

### 기능 요구 사항

| 요구사항 | 달성 | 실제 결과 | 확인할 곳 |
| --- | --- | --- | --- |
| `monitor.sh`를 `$AGENT_HOME/bin`에, agent-dev:agent-core 750 (권한 확인 출력) | O | `agent-dev:agent-core 750 /home/agent-admin/agent-app/bin/monitor.sh` | [기록](docs/worklog.md#1-스크립트-배치와-권한) |
| 수동 실행과 cron 자동 실행은 모두 agent-admin 계정 | O | 수동은 `sudo -u agent-admin`, cron 기록은 `(agent-admin) CMD` | [수동](docs/worklog.md#1-스크립트-배치와-권한), [cron](docs/worklog.md#9-cron-등록과-자동-실행) |
| `check_process`: 앱 프로세스(x86 또는 arm64)가 하나 이상이면 정상 (`pgrep -f`) | O | `Checking process 'agent-app-linux-x86' ... [OK] (PID: 2434)` | [코드](bin/monitor.sh#L52-L58), [설명](#프로세스-확인-명령-pgrep--f) |
| `check_port`: 15034/tcp 리슨 상태 | O | `Checking port 15034 ... [OK]`, 닫히면 `port 15034/tcp is not listening` | [코드](bin/monitor.sh#L60-L65), [기록](#프로세스와-포트를-둘-다-보는-이유) |
| 프로세스가 없거나 리슨이 아니면 경고 로그 후 종료 코드 1, 앱을 종료해 재현 | O | `process 'agent-app-linux-x86' is not running`, 종료 코드 1 | [기록](#애플리케이션-종료), [코드](bin/monitor.sh#L139-L150) |
| 프로세스와 포트 확인 명령어, 선택한 이유 | O | 이름만 적은 `pgrep`은 0건, 접속 시험 `nc`는 셋째부터 실패 | [설명](#명령과-방식을-고른-이유), [기록](docs/worklog.md#12-점검-명령을-고른-이유) |
| `check_firewall`: 비활성이면 `[WARNING]` firewall 경고를 남기고 중단하지 않음 | O | `[WARNING] firewall inactive` 뒤에도 로그를 남기고 종료 코드 0 | [기록](#방화벽-비활성), [코드](bin/monitor.sh#L154-L159) |
| 일반 계정이 쓸 수 있는 확인 방법과 이유, 끄고 확인한 뒤 다시 켜기 | O | `sudo -n /usr/sbin/ufw status`, 시험 뒤 `Status: active` | [설명](#방화벽-확인-방법-sudo--n-ufw-status), [기록](docs/worklog.md#5-방화벽-비활성-상태) |
| `collect_usage`: 시스템 전체 CPU, 메모리, 루트 파티션 디스크 사용률 | O | `CPU Usage  : 5.8%`, `MEM Usage  : 8.6%`, `DISK Used  : 28%` | [코드](bin/monitor.sh#L86-L104), [설명](#세-사용률의-계산) |
| CPU 20%, 메모리 10%, 디스크 80% 초과 시 콘솔과 경고 파일에 경고 | O | `MEM threshold exceeded (18.4% > 10%)`, `DISK threshold exceeded (86% > 80%)` | [코드](bin/monitor.sh#L170-L181), [기록](docs/worklog.md#7-메모리와-디스크-임계값) |
| CPU 부하를 만들어 임계값 초과 경고를 재현하고 콘솔 줄 남기기 | O | `[WARNING] CPU threshold exceeded (99.8% > 20%)` | [기록](#cpu-부하) |
| 세 임계값이 각각 무엇을 뜻하는지 설명 | O | 코어 4개 중 0.8개, 16GB 중 1.6GB, 남은 공간 5분의 1 | [설명](#임계값-세-개가-뜻하는-것) |
| `monitor.log`에 지정 형식(시각, PID, CPU, MEM, DISK_USED)으로 누적 | O | `[2026-12-23 19:16:22] PID:2434 CPU:5.8% MEM:8.6% DISK_USED:28%` | [기록](docs/worklog.md#2-정상-상태), [누적](docs/worklog.md#8-로그-포맷과-누적), [코드](bin/monitor.sh#L187-L193) |
| 일반 로그에는 형식 줄만, 모든 경고는 `monitor-warn.log`, 실패 실행은 기록 없음 | O | 형식이 다른 줄 0개, 실패 앞뒤 모두 `23 /var/log/agent-app/monitor.log` | [기록](docs/worklog.md#8-로그-포맷과-누적), [실패](docs/worklog.md#3-애플리케이션-종료-상태) |
| agent-admin의 cron에 매분 실행 등록 | O | `* * * * * /home/agent-admin/agent-app/bin/monitor.sh` | [기록](docs/worklog.md#9-cron-등록과-자동-실행) |
| 1~2분 안에 로그 증가와 cron 실행 기록 확인, 수동 실행과 구분 | O | 90초 뒤 1줄에서 3줄, syslog에 없는 줄이 수동 실행 | [설명](#목표-3-스케줄-실행으로-주기화하는-방법과-확인-방법), [기록](docs/worklog.md#9-cron-등록과-자동-실행) |
| cron에서도 돌도록 스크립트 안에서 경로와 환경 변수 설정 | O | 환경 변수를 비운 `env -i` 실행도 종료 코드 0 | [코드](bin/monitor.sh#L10-L37), [기록](docs/worklog.md#10-cron-환경의-차이) |
| 파일 10MB 제한, `monitor.log` 포함 최대 10개 (설정과 동작 방식) | O | 한도까지 12번 채워도 10개, 파일 하나는 `10485720`바이트 이하 | [코드](bin/monitor.sh#L111-L123), [기록](docs/worklog.md#11-로그-용량-관리) |
| 용량 관리 방식과 선택한 이유 | O | 쓰기 직전에 검사. logrotate는 기본 하루 한 번 검사 | [설명](#로그-용량-관리-방식-스크립트-안의-rotate_log) |

### 제약 사항

| 요구사항 | 달성 | 실제 결과 | 확인할 곳 |
| --- | --- | --- | --- |
| 관제 스크립트는 Bash로 작성 | O | 첫 줄이 `#!/bin/bash` | [코드](bin/monitor.sh#L1) |
| 제공 애플리케이션의 코드는 수정하지 않음 | O | 받은 실행 파일과 서버에서 도는 파일의 해시가 같음 | [기록](docs/worklog.md#18-원상-복구-확인) |
| cron 자동 실행은 수동 결과가 아닌 실제 실행 기록과 로그로 확인 | O | cron 실행 35번이 로그 29줄, `[ERROR]` 5줄, 시작 실패 1번과 일치 | [기록](docs/worklog.md#8-로그-포맷과-누적) |
| 결과와 오류는 실제 실행에서 얻고, 판단 기준과 선택 이유를 설명으로 작성 | O | 출력 블록은 터미널에 찍힌 원문 | [내역서](docs/worklog.md), [판단 기준](#목표-2-실패로-끝낼-항목과-경고만-남길-항목을-나누는-기준) |
| 점검을 위해 바꾼 서버 상태는 원래대로 복구 | O | 방화벽 `Status: active`, 부하를 멈춘 뒤 `CPU Usage  : 3.7%` | [기록](docs/worklog.md#18-원상-복구-확인) |

### 보너스 과제

| 요구사항 | 달성 | 실제 결과 | 확인할 곳 |
| --- | --- | --- | --- |
| 관제 로그의 CPU, 메모리, 디스크 평균, 최대, 최소, 표본 수를 한 화면에 출력 | O | `CPU       12.2     30.3      2.5       16   2026-12-23 19:24:01` | [코드](bin/report.sh#L34-L57), [설명](#보너스-1-요약-리포트) |
| 시작 시각과 종료 시각을 받아 그 구간만 분석 (선택) | O | `Period  : 2026-12-23 19:04:01 ~ 2026-12-23 19:05:01` | [코드](bin/report.sh#L15-L22), [기록](docs/worklog.md#14-보너스-1-요약-리포트) |
| 7일 지난 로그는 압축해 `archive/`로 옮기고 30일 지난 압축 파일은 삭제 | O | `[INFO] done: archived=2 deleted=1 failed=0` (파일의 마지막 기록 시각 기준) | [설명](#보너스-2-시간-기준-보존-정책), [코드](bin/archive.sh#L37-L82) |
| 디렉토리 없음, 권한 부족, 대상 0개의 예외 처리 | O | `[ERROR] log directory not found: /var/log/agent-app`, `archived=0` | [설명](#보너스-2-시간-기준-보존-정책), [코드](bin/archive.sh#L24-L35) |

## 과제 목표별 설명

| 과제 목표 | 한 문장 답 | 자세히 |
| --- | --- | --- |
| 셸 스크립트로 프로세스, 포트, 리소스 상태를 수집하고 로그로 남기는 흐름을 설명할 수 있다 | cron이 부른 스크립트가 프로세스, 포트, 방화벽, 사용률을 차례로 보고 값 네 개를 로그 한 줄로 덧붙입니다. | [목표 1](#목표-1-상태를-수집하고-로그로-남기는-흐름) |
| 실패로 종료할 항목과 경고만 남길 항목을 나누는 기준을 설명할 수 있다 | 지금 서비스를 못 쓰거나 점검 자체가 안 되면 종료 코드 1로 끝내고, 돌고 있지만 위험한 것은 경고만 남깁니다. | [목표 2](#목표-2-실패로-끝낼-항목과-경고만-남길-항목을-나누는-기준) |
| 스케줄 실행으로 관제를 주기화하는 방법과 확인 방법을 설명할 수 있다 | agent-admin의 crontab(예약 목록)에 매분 줄을 넣고, 등록 목록, cron 실행 기록, 늘어난 로그를 함께 확인합니다. | [목표 3](#목표-3-스케줄-실행으로-주기화하는-방법과-확인-방법) |
| 로그 보존 정책이 왜 필요한지 설명할 수 있다 | 로그는 저절로 줄지 않아 디스크를 채우면 서비스까지 막히고, 너무 빨리 지우면 원인을 못 찾기 때문입니다. | [목표 4](#목표-4-로그-보존-정책이-필요한-이유) |
| 스크립트의 소유자와 실행 계정이 다를 때 필요한 권한 조건을 설명할 수 있다 | 실행 계정이 파일을 읽고 실행할 수 있고, 가는 길 폴더를 지나가고(x), 결과 파일에 쓸(w) 수 있어야 합니다. | [목표 5](#목표-5-소유자와-실행-계정이-다를-때의-권한-조건) |

## 자주 묻는 질문

### CPU, 메모리, 디스크 값은 어떤 명령으로 어떻게 구하나요?

CPU는 `/proc/stat`의 누적 시간을 1초 간격으로 두 번 읽어, 늘어난 시간 가운데 일한 비율을 냅니다. 메모리는 `/proc/meminfo`의 전체에서 `MemAvailable`(바로 내줄 수 있는 양)을 뺀 비율이고, 디스크는 `df -P /`의 루트 파티션 사용률입니다. 컨테이너에서는 CPU와 메모리가 호스트 전체의 값입니다. ([계산](#세-사용률의-계산))

### 임계값은 왜 20%, 10%, 80%인가요?

요구사항이 정한 값입니다. CPU 20%와 메모리 10%는 낮은 편이라 시험 부하 없이도 넘은 적이 있습니다. 실제 서비스라면 평소 값을 재서 다시 정해야 합니다. 디스크는 누가 지우기 전에는 줄지 않아 가득 차기 전인 80%에서 알립니다. ([뜻](#임계값-세-개가-뜻하는-것))

### cron에서는 왜 절대 경로를 쓰고 환경 변수를 따로 정하나요?

cron은 로그인 셸이 아니어서 `AGENT_HOME` 같은 환경 변수가 없고, `PATH`도 서버마다 다를 수 있습니다. crontab에 경로 없이 `monitor.sh`만 적으니 `monitor.sh: not found`로 실패했습니다. 그래서 crontab에는 전체 경로를 적고, `PATH`와 `AGENT_HOME`은 스크립트 안에서 정합니다. ([비교](#목표-3-스케줄-실행으로-주기화하는-방법과-확인-방법))

### 포트에 직접 접속해 보면 더 확실하지 않나요?

이 프로그램은 접속 대기 자리가 하나뿐이고 들어온 연결을 꺼내 가지 않아, `nc`(직접 접속하는 명령) 시험이 셋째부터 실패했습니다. 그래서 커널의 목록만 읽는 `ss`를 씁니다. 대신 리슨 중에 멈춰 선 프로그램은 정상으로 나오므로, 응답까지 확인하려면 상태 확인용 요청이 필요합니다. 이 프로그램은 연결을 꺼내 가지 않으므로 그 방법은 요청에 답하는 서비스에서만 쓸 수 있습니다. ([시험](#포트-확인-명령-ss))

### 로그가 계속 커지면 어떻게 되나요? 왜 크기 기준 10개인가요?

한 줄을 더하면 10MB를 넘을 때 `monitor.log`를 `.1`로 넘기고 번호를 하나씩 밀며, 가장 오래된 `.9`는 사라집니다. 10MB와 10개는 요구사항이 정한 값이고, 크기 기준이라 갑자기 불어나도 `monitor.log`와 번호 파일의 합계는 100MB를 넘지 않고, 경고 파일에도 같은 규칙을 씁니다. 오래된 기록을 치우는 일은 시간 기준인 `archive.sh`가 맡습니다. ([설명](#로그-용량-관리-방식-스크립트-안의-rotate_log))

### 두 실행이 겹치면 어떻게 되나요?

지금은 겹침을 막는 잠금이 없습니다. 로그는 `>>`로 파일 끝에 덧붙여 서로의 줄을 덮어쓰지 않지만, 10MB 경계에서 둘이 동시에 번호를 밀면 번호 파일이 덮어써져 사라질 수 있습니다. 막으려면 `flock`(파일에 잠금을 걸어 한 번에 하나만 실행하는 명령)을 씁니다. ([고칠 곳](#이렇게-바뀌면-어디를-고치나))

### 실제 관제 서비스와는 무엇이 다른가요?

이 스크립트는 한 서버 안에서 1분에 한 번 보고 파일에 적을 뿐이라, 알림을 보내지 않고 cron이 멈춰도 아무 말이 없습니다. 컨테이너를 다시 켠 뒤 65초 동안 로그가 늘지 않았는데 오류도 없었습니다. 보통의 관제 서비스는 서버 밖에서 값을 모아 알림을 보내고, 새 기록이 끊긴 것도 이상으로 봅니다. ([한계](#한계와-설계가-바뀔-때))

## 실습 환경

- **실습 서버**: Docker 컨테이너 1대. 이미지 `ubuntu:22.04`(22.04.5 LTS)에 필요한 도구를 더했고 `--init --cap-add NET_ADMIN`으로 띄웠습니다. x86_64, CPU 코어 4개, 메모리 약 16GB, 시간대 KST입니다. 이 서버의 기록은 모두 2026-12-23 저녁의 것입니다.
- **준비**: 미션이 준 `setup.sh`(`sudo bash setup.sh`)로 그룹, 계정, 방화벽(20022, 15034 허용), cron, 애플리케이션을 준비했습니다([worklog 0](docs/worklog.md#0-실습-서버-준비)).
- **계정**: sudo를 쓸 수 있는 일반 계정 `labadmin`. `setup.sh`가 만든 `agent-admin`(실행), `agent-dev`(스크립트 소유), `agent-test`(핵심 그룹이 아닌 계정).
- **CPU와 메모리 값은 호스트 전체의 값입니다.** 컨테이너의 `/proc/stat`과 `/proc/meminfo`는 컨테이너를 올린 컴퓨터 전체를 보여 줍니다. 같은 호스트의 다른 작업이 섞여 값이 튀는 분이 있습니다.
- **제공 프로그램은 일부러 부하를 냅니다.** 메모리를 256MB까지, CPU를 10단계로 올렸다 내리기를 반복합니다(프로그램 로그의 `Cycle: 0 -> 256MB/Lv10 -> 0`). 그래서 아무 일이 없어도 CPU가 20%를 넘는 분이 있습니다.
- `systemd`가 없어 cron 실행 기록은 `journalctl`이 아니라 `/var/log/syslog`(rsyslog)로 봅니다. IPv6가 없어 `ss`와 `ufw`에 `(v6)` 줄이 나오지 않습니다.
- 제공 프로그램과 `setup.sh`는 미션의 제공 자료라 저장소에 넣지 않았습니다.

## 실행 방법

```bash
# 1) 서버 준비. 미션이 준 setup.sh와 실행 파일이 있는 폴더에서 실행합니다.
sudo bash setup.sh

# 2) 배치. 저장소 폴더에서 실행합니다. $AGENT_HOME이 비어 있는 셸에서는 /bin이 바뀔 수 있어 전체 경로를 적었습니다.
sudo install -d -o agent-dev -g agent-core -m 751 /home/agent-admin/agent-app/bin
sudo install -o agent-dev -g agent-core -m 750 bin/monitor.sh /home/agent-admin/agent-app/bin/monitor.sh

# 3) 손으로 한 번 실행하고 종료 코드를 봅니다.
sudo -u agent-admin /home/agent-admin/agent-app/bin/monitor.sh
echo $?

# 4) 매분 자동 실행을 등록합니다. 이 명령은 agent-admin의 기존 crontab을 덮어씁니다.
echo '* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log' | sudo -u agent-admin crontab -

# 5) 1~2분 뒤 등록, 실행 기록, 결과를 차례로 확인합니다. /var/log/syslog가 없으면 rsyslog를 설치하고 켠 뒤 봅니다.
sudo -u agent-admin crontab -l
sudo grep CRON /var/log/syslog | tail -3
sudo tail -3 /var/log/agent-app/monitor.log
```

보너스 스크립트도 같은 방법으로 `$AGENT_HOME/bin`에 두고 agent-admin으로 실행합니다.

```bash
sudo install -o agent-dev -g agent-core -m 750 bin/report.sh bin/archive.sh /home/agent-admin/agent-app/bin/
sudo -u agent-admin /home/agent-admin/agent-app/bin/report.sh                                              # 전체 요약
sudo -u agent-admin /home/agent-admin/agent-app/bin/report.sh "$(date +%F) 00:00" "$(date +%F) 23:59"      # 구간 요약 (오늘)
sudo -u agent-admin /home/agent-admin/agent-app/bin/archive.sh                                             # 오래된 로그 정리
# 매일 0시 10분 정리를 등록합니다. 두 번 실행하면 같은 줄이 두 번 들어갑니다.
(sudo -u agent-admin crontab -l; echo '10 0 * * * /home/agent-admin/agent-app/bin/archive.sh >> /var/log/agent-app/archive-cron.log 2>&1') | sudo -u agent-admin crontab -
```

## 상태마다 달라지는 결과

| 상태 | 만든 방법 | 달라진 콘솔 줄 | 종료 코드 | monitor.log | monitor-warn.log |
|---|---|---|---|---|---|
| 정상 | 그대로 | 모두 `[OK]` | 0 | 한 줄 추가 | 그대로 |
| 애플리케이션 종료 | `pkill` | `Checking process ... [FAIL]` | 1 | 그대로 | `[ERROR]` 한 줄 |
| [포트만 닫힘](#프로세스와-포트를-둘-다-보는-이유) | 포트를 열기 전에 멈춰 세움 | `Checking port 15034 ... [FAIL]` | 1 | 그대로 | `[ERROR]` 한 줄 |
| 방화벽 꺼짐 | `ufw disable` | `Checking firewall ... [WARN]` | 0 | 한 줄 추가 | `[WARNING]` 한 줄 (임계값도 넘으면 더 붙음) |
| CPU 부하 | `yes` 4개 | `CPU threshold exceeded` | 0 | 한 줄 추가 | `[WARNING]` 한 줄 |

### 정상

```text
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:16:22
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 2434)
Checking port 15034 ... [OK]
[STATUS CHECK]
Checking firewall ... [OK]
[RESOURCE MONITORING]
CPU Usage  : 5.8%
MEM Usage  : 8.6%
DISK Used  : 28%
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
```

### 애플리케이션 종료

애플리케이션을 종료한 상태입니다. 첫 점검에서 바로 끝나므로 뒤의 항목이 없습니다.

```text
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:11:32
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [FAIL]
[ERROR] health check failed: process 'agent-app-linux-x86' is not running
labadmin@agent-server:~$ echo $?
1
```

### 방화벽 비활성

방화벽을 끈 상태입니다. 경고가 남아도 끝까지 가서 로그를 남깁니다.

```text
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:08:37
...
[STATUS CHECK]
Checking firewall ... [WARN]
[WARNING] firewall inactive
[RESOURCE MONITORING]
CPU Usage  : 27.9%
MEM Usage  : 6.5%
DISK Used  : 28%
[WARNING] CPU threshold exceeded (27.9% > 20%)
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
```

### CPU 부하

코어 4개를 모두 쓰는 부하를 준 상태입니다.

```text
labadmin@agent-server:~$ sleep 1; date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:09:23
...
[RESOURCE MONITORING]
CPU Usage  : 99.8%
MEM Usage  : 6.7%
DISK Used  : 28%
[WARNING] CPU threshold exceeded (99.8% > 20%)
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
labadmin@agent-server:~$ sudo tail -1 /var/log/agent-app/monitor.log
[2026-12-23 19:09:23] PID:1200 CPU:99.8% MEM:6.7% DISK_USED:28%
labadmin@agent-server:~$ sudo grep CPU /var/log/agent-app/monitor-warn.log | tail -1
[2026-12-23 19:09:23] [WARNING] CPU threshold exceeded (99.8% > 20%)
```

## 스크립트 읽기

아래에서 '행'은 `bin/monitor.sh`의 줄 번호입니다.

| 행 | 하는 일 | 이렇게 쓴 이유 |
|---|---|---|
| 15~20 | `PATH`, `LC_ALL`, `umask` 고정 | 누가 어떤 환경에서 부르든 같은 명령을 찾고, 같은 언어로 출력하고, 같은 권한의 파일을 만들게 함 |
| 22~37 | 경로, 포트, 임계값, 실행 파일 이름 | 바꿀 값을 한곳에 모음. 이름은 `uname -m`으로 x86과 arm64를 구분 |
| 40 | `NOW`를 한 번만 구함 | 한 번의 실행이 남긴 로그와 경고의 시각이 같아져 서로 맞춰 볼 수 있음 |
| 52~58 | `check_process` | 있으면 번호를 `PID`에 넣고 0, 없으면 1을 돌려줌 |
| 60~65 | `check_port` | 리슨 소켓 목록이 비었으면 1 |
| 67~78 | `check_firewall` | 커널의 실제 상태를 먼저 묻고, 권한이 없을 때만 설정 파일로 대신함 |
| 80~104 | `cpu_ticks`, `collect_usage` | 세 사용률을 구해 변수에 넣음. 하나라도 비면 1 |
| 106~109 | `over_limit` | bash의 `[ ]`는 정수만 비교하므로 소수 비교는 awk에 맡김. 같으면 넘은 것이 아님 |
| 111~123 | `rotate_log` | 한 줄을 더하면 10MB를 넘을 파일을 번호 파일로 넘김 |
| 125~131 | `record` | 같은 문구를 콘솔과 경고 파일에 함께 남김 |
| 139~150 | 프로세스, 포트 분기 | 비정상이면 기록하고 `exit 1` |
| 154~181 | 방화벽, 임계값 분기 | 넘으면 기록하고 계속 |
| 187~199 | 로그 한 줄과 `exit 0` | `>>`로 덧붙임. 쓰지 못하면 0이 아니라 1로 끝냄 |

함수는 `return 0`(정상)과 `return 1`(비정상)로 판정만 돌려주고, 무엇을 할지는 부르는 쪽이 정합니다. 그래서 "실패로 끝낼지, 경고만 할지"를 바꾸려면 함수가 아니라 139~181행만 고치면 됩니다.

### 파일과 함수를 이렇게 나눈 이유

| 나눈 것 | 이유 | 합치면 생기는 문제 |
|---|---|---|
| `monitor.sh` 안의 함수 | 점검하는 법(함수)과 판정 뒤의 처리(분기)를 따로 고침 | 명령과 `exit`가 섞여, 방화벽 확인 방법만 바꾸려 해도 종료 규칙까지 건드리게 됨 |
| `monitor.sh`와 `report.sh` | 하나는 매분 기록하고, 하나는 사람이 필요할 때 읽기만 함 | 리포트 코드의 오류가 점검을 멈출 수 있고, 매분 출력에 요약이 섞임 |
| `monitor.sh`와 `archive.sh` | 매분 할 일과 하루 한 번 할 일이 다름. crontab 줄도 따로 | 점검이 1로 끝나는 장애 중에는 뒤에 둔 정리 작업이 실행되지 않고, 압축 실패가 점검 실패로 보임 |

미션은 점검부터 용량 관리까지를 `monitor.sh` 한 파일에 담으라고 정했으므로 더 쪼개지 않았습니다. 보너스 두 개만 별도 파일입니다. 대신 번호를 미는 규칙이 `monitor.sh`와 `archive.sh` 두 곳에 있어, 파일 수(`LOG_KEEP`)를 바꾸면 둘 다 고쳐야 합니다. 10개보다 늘리면 `report.sh`와 `archive.sh`에서 번호 파일을 찾는 `[1-9]`도 고쳐야 합니다.

## 과제 목표 자세히

### 목표 1. 상태를 수집하고 로그로 남기는 흐름

**프로세스**는 실행 중인 프로그램 하나이고 번호(PID)가 붙습니다. **포트**는 한 컴퓨터 안에서 통신을 받을 프로그램을 구분하는 번호입니다. 어떤 프로그램이 "이 번호로 오는 연결을 받겠다"고 커널(운영체제의 핵심)에 등록한 상태를 **리슨**이라고 합니다. **리소스**는 CPU, 메모리, 디스크처럼 나눠 쓰는 자원입니다.

```text
[흐름]  cron(매분) 또는 사람  ->  monitor.sh (agent-admin 계정)

  1. check_process    pgrep -f                       없음 -> 경고 파일에 [ERROR]   -> exit 1
  2. check_port       ss -Hltn                       닫힘 -> 경고 파일에 [ERROR]   -> exit 1
  3. check_firewall   sudo -n ufw status             꺼짐 -> 경고 파일에 [WARNING] -> 계속
  4. collect_usage    /proc/stat, /proc/meminfo, df  세 값을 CPU, MEM, DISK 변수에 저장
  5. over_limit x 3   값과 임계값 비교               넘음 -> 경고 파일에 [WARNING] -> 계속
  6. printf >>        monitor.log에 한 줄 추가       -> exit 0
```

값은 변수로 흐릅니다. 1번이 `PID`를, 4번이 `CPU`, `MEM`, `DISK`를 채우고 6번이 네 값을 정해진 형식에 끼워 넣습니다. 그래서 [정상 실행](#정상)에서 콘솔에 나온 5.8%, 8.6%, 28%가 로그에는 `[2026-12-23 19:16:22] PID:2434 CPU:5.8% MEM:8.6% DISK_USED:28%` 한 줄로 남았습니다.

로그가 둘인 이유는 읽는 목적이 다르기 때문입니다. `monitor.log`는 모든 줄의 모양이 같아 계산에 쓰고(보너스 1), `monitor-warn.log`는 이상이 있던 순간만 모아 사람이 읽습니다.

### 목표 2. 실패로 끝낼 항목과 경고만 남길 항목을 나누는 기준

질문 하나로 나눕니다. **"지금 서비스가 멈췄는가, 아니면 아직 돌지만 위험한가?"**

| 구분 | 항목 | 판단 |
|---|---|---|
| 실패, 종료 코드 1 | 프로세스 없음, 포트 닫힘 | 사용자가 지금 서비스를 쓸 수 없음 |
| 실패, 종료 코드 1 | 사용률을 못 구함, 로그를 못 씀 | 점검 자체가 안 됨. 0으로 끝내면 "이상 없음"으로 오해함 |
| 경고, 계속 진행 | 방화벽 꺼짐, 세 임계값 초과 | 서비스는 돌고 있음. 두면 나빠질 수 있음 |

- **실패에서 바로 끝내는 이유**: 점검의 답이 이미 나왔고, 프로세스가 없으면 로그 형식의 `PID:` 자리를 채울 값도 없습니다.
- **경고에서 끝내지 않는 이유**: 위험한 순간의 숫자가 나중에 원인을 찾을 자료입니다. 경고에서 끝냈다면 CPU가 99.8%였던 `[2026-12-23 19:09:23]` 줄이 로그에 없었을 것입니다.

종료 코드는 다른 프로그램이 읽는 결과입니다. `monitor.sh || 알림명령`처럼 0이 아닐 때만 다음 일을 시킬 수 있습니다. cron은 종료 코드를 따로 알려 주지 않으므로 실패도 파일에 `[ERROR]`로 남깁니다. 경고는 `[WARNING]`이라 `grep ERROR`만으로 멈춘 시각을 골라낼 수 있습니다.

대안으로 Nagios 같은 관제 도구는 0 정상, 1 경고, 2 위험으로 더 나눕니다. 이 미션은 0과 1만 쓰므로 "경고가 있었는지"는 종료 코드로 알 수 없고 경고 파일을 봐야 합니다.

### 목표 3. 스케줄 실행으로 주기화하는 방법과 확인 방법

**cron**은 매분 깨어나 예약 목록(crontab)을 보고, 시각이 맞는 줄을 그 목록 주인의 계정으로 실행하는 상주 프로그램입니다. `* * * * *`는 분, 시, 일, 월, 요일이 모두 "아무 때나"라서 매분이라는 뜻입니다.

확인은 세 가지를 모두 봐야 합니다. 하나만으로는 빈틈이 있습니다.

| 확인 | 명령 | 이것만으로는 모르는 것 |
|---|---|---|
| 등록 | `crontab -l` | cron이 실제로 돌고 있는지 |
| 실행 기록 | `grep CRON /var/log/syslog` | 실행된 스크립트가 성공했는지 |
| 결과 | `wc -l`, `tail`로 본 `monitor.log` | 사람이 실행한 줄인지 cron이 실행한 줄인지 |

```text
labadmin@agent-server:~$ sudo cat /var/log/agent-app/monitor.log
[2026-12-23 19:03:45] PID:742 CPU:8.7% MEM:14.8% DISK_USED:28%
[2026-12-23 19:04:01] PID:742 CPU:9.2% MEM:7.8% DISK_USED:28%
[2026-12-23 19:05:01] PID:742 CPU:5.0% MEM:6.6% DISK_USED:28%
labadmin@agent-server:~$ sudo grep CRON /var/log/syslog
...
Dec 23 19:04:01 agent-server CRON[853]: (agent-admin) CMD (/home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log)
Dec 23 19:05:01 agent-server CRON[883]: (agent-admin) CMD (/home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log)
```

syslog에 있는 `19:04:01`, `19:05:01`이 cron이 만든 줄입니다. syslog에 없는 `19:03:45`는 손으로 실행한 줄입니다.

**cron 환경은 로그인 셸과 다릅니다.** 두 환경을 실제로 찍어 비교한 결과입니다.

| 항목 | agent-admin 로그인 셸 | cron | 스크립트의 대비 |
|---|---|---|---|
| `AGENT_HOME` 등 4종 | 있음 | 없음 | `AGENT_HOME`은 22행, 포트는 25행에서 직접 정함. 나머지 둘은 점검에 쓰지 않음 |
| 셸 | `/bin/bash` | `/bin/sh` | 첫 줄 `#!/bin/bash`로 bash를 지정 |
| `PATH` | `/usr/sbin` 있음 | 이 서버는 있음. Ubuntu 22.04의 cron이 `-P`(물려받기) 옵션으로 뜨기 때문. `-P`가 없는 cron은 `/usr/bin:/bin`뿐 | 15행에서 직접 정함 |
| 출력 언어 | 지정 없음. 한국어로 정해 둔 서버도 있음 | 지정 없음 | 17행에서 `LC_ALL=C`(영어)로 고정 |
| 콘솔 출력 | 화면에 보임 | 볼 사람이 없음 (`/dev/null`로 버림) | 경고를 파일에도 남김 |

**절대 경로**(`/`부터 적은 전체 경로)를 쓰는 이유도 같습니다. crontab에 `monitor.sh`만 적어 보니 이렇게 실패했습니다.

```text
labadmin@agent-server:~$ cat /tmp/cron-relative.txt
/bin/sh: 1: monitor.sh: not found
```

**cron을 고른 이유**: `while true; do ...; sleep 60; done`은 그 반복문을 돌리던 셸이 죽거나 서버가 다시 켜지면 점검도 끝나고, 실행 시간만큼 간격이 밀립니다. systemd 타이머는 기록과 밀린 실행 처리가 더 좋지만 systemd가 있어야 하는데 이 컨테이너에는 없습니다. 애플리케이션이 스스로 점검하게 하면 애플리케이션이 죽을 때 점검도 함께 죽습니다. cron은 대부분의 리눅스에 있고, 한 번이 실패해도 다음 분에 새로 시작합니다.

### 목표 4. 로그 보존 정책이 필요한 이유

**로그는 스스로 줄지 않습니다.** 한 줄이 약 64바이트이고 하루에 1,440줄이 쌓이므로 하루 약 90KB, 한 파일이 10MB가 되는 데 약 114일입니다. 작아 보여도 정책이 필요한 이유는 세 가지입니다.

1. 디스크가 가득 차면 로그만 멈추는 것이 아니라 애플리케이션의 파일 쓰기도 실패합니다. 감시하려고 만든 기록이 장애의 원인이 됩니다.
2. 커지는 속도는 일정하지 않습니다. 경고 네 가지가 매분 나오면 경고 파일은 하루 약 360KB로 네 배 빨라집니다.
3. 반대로 너무 빨리 지우면 원인을 찾을 수 없습니다. 며칠 지나서야 발견되는 장애도 있습니다.

그래서 기준을 두 개 둡니다. 서로 못 막는 것을 막아 줍니다.

| 기준 | 설정 | 막는 것 | 이것만으로 못 막는 것 |
|---|---|---|---|
| 용량, `rotate_log` | 파일 하나 10MB, 최대 10개 | 갑자기 커진 로그가 디스크를 채우는 것. `monitor.log`는 모두 합쳐 100MB를 넘지 않음 | 몇 년 전 기록이 계속 남는 것 |
| 시간, `archive.sh` | 7일 지나면 압축, 30일 지나면 삭제 | 오래된 기록이 끝없이 남는 것 | 하루 만에 폭증하는 것 |

**이 정책이 다루지 않는 것**도 있습니다. 제공 프로그램이 직접 쓰는 `agent_app.log`는 약 21분 만에 55,466바이트가 되었습니다. 이 속도면 하루 약 3.7MB로 `monitor.log`보다 40배 빠릅니다. 프로그램이 파일을 계속 열어 두고 쓰므로 `mv`로 옮기면 옮긴 파일에 계속 써 버립니다. 실제 서버라면 이 파일은 logrotate의 `copytruncate`(복사한 뒤 원본을 비움)로 따로 관리해야 합니다.

### 목표 5. 소유자와 실행 계정이 다를 때의 권한 조건

스크립트는 agent-dev가 소유하고 agent-admin이 실행합니다. 고치는 사람과 돌리는 계정을 나누면, 매분 자동으로 도는 계정은 스크립트 파일의 내용을 직접 고치지 못합니다. agent-admin으로 고쳐 보면 막힙니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin sh -c 'echo "# test" >> /home/agent-admin/agent-app/bin/monitor.sh'
sh: 1: cannot create /home/agent-admin/agent-app/bin/monitor.sh: Permission denied
```

대신 실행 계정에게 필요한 권한을 따로 갖춰야 합니다. 하나씩 빼면서 확인한 조건입니다([worklog 13](docs/worklog.md#13-권한-조건-시험)).

| 조건 | 이 서버에서 | 빠졌을 때의 실제 결과 |
|---|---|---|
| 실행 계정이 파일의 그룹에 속함 | agent-admin은 agent-core 소속 | agent-test로 실행하면 `Permission denied`, 종료 코드 1 |
| 그룹에 `r`과 `x`가 모두 있음 | `750`의 가운데 `r-x` | `710`이면 `/bin/bash: ... Permission denied`, 126. 스크립트는 bash가 읽어서 실행하기 때문 |
| 가는 길의 디렉터리마다 `x`가 있음 | `bin`은 `751` | `741`이면 파일이 `750`이어도 `Permission denied`, 126. 디렉터리의 `x`는 "지나가기"이기 때문 |
| 결과를 쓸 파일과 디렉터리에 `w`가 있음 | 로그 디렉터리 `2770`, 로그 파일 `660` | 로그가 root 소유 `640`이면 `[ERROR] cannot write /var/log/agent-app/monitor.log`, 1 |
| 관리자 명령은 필요한 것만 허용 | sudoers에 `ufw status` 하나 | 허용이 없는 agent-dev는 `sudo: a password is required` |

**750인 이유**: 주인은 고칠 수 있고(7), 핵심 그룹은 읽고 실행만 하고(5), 나머지는 내용을 읽을 수도 없습니다(0). `755`면 아무나 내용을 읽고 실행할 수 있고, `770`이면 실행 계정이 스크립트를 고칠 수 있어 소유자를 나눈 의미가 없어집니다.

**남는 틈**: `bin`의 상위 디렉터리 `$AGENT_HOME`은 agent-admin 소유입니다. 그래서 agent-admin은 파일은 못 고쳐도 `bin` 디렉터리의 이름을 통째로 바꿀 수 있습니다(실제로 됩니다). 완전히 막으려면 스크립트를 `/opt`처럼 root가 가진 경로에 두어야 합니다. 이 미션은 경로를 `$AGENT_HOME/bin`으로 정했습니다.

## 명령과 방식을 고른 이유

### 프로세스 확인 명령: `pgrep -f`

```bash
PID="$(pgrep -f "^($AGENT_HOME/|\./)?$APP_NAME( |\$)" | head -n 1)"   # 55행
```

`pgrep`은 조건에 맞는 프로세스 번호를 찾아 주는 명령입니다. `-f`는 이름 대신 **전체 명령줄**(실행할 때 쓴 글자 전체)과 비교하라는 뜻입니다. `^`는 명령줄의 맨 앞, `( |$)`는 이름 바로 뒤가 빈칸이거나 끝이라는 조건입니다.

```text
labadmin@agent-server:~$ pgrep agent-app-linux-x86
labadmin@agent-server:~$ echo $?
1
labadmin@agent-server:~$ pgrep agent-app-linux
2434
2462
labadmin@agent-server:~$ pgrep -af agent-app-linux-x86 | cut -c 1-90
2430 sudo -u agent-admin env AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 AGENT
2433 sudo -u agent-admin env AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 AGENT
2434 /home/agent-admin/agent-app/agent-app-linux-x86
2462 /home/agent-admin/agent-app/agent-app-linux-x86
```

| 다른 방법 | 쓰지 않은 이유 |
|---|---|
| `pgrep agent-app-linux-x86` | 커널은 프로세스 이름을 15자까지만 보관합니다. 19자인 이 이름은 `agent-app-linux`로 잘려 있어 0건이 나왔습니다. |
| `pgrep -f`에 이름만 | 이름이 명령줄 어디에 있든 잡습니다. 위 출력에서도 프로그램을 띄운 `sudo` 두 개가 함께 나왔습니다. 프로그램이 죽고 이런 프로세스만 남으면 정상으로 잘못 판정합니다. |
| `ps -ef \| grep 이름` | 거르는 `grep` 자신이 목록에 잡혀, 꺼져 있어도 한 줄이 남습니다. |
| PID 파일 읽기 | 프로그램이 번호를 파일에 적어 주어야 하는데 이 프로그램은 만들지 않습니다. 파일이 있어도 죽은 뒤의 옛 번호일 수 있습니다. |

### 포트 확인 명령: `ss`

```bash
[ -n "$(ss -Hltn "sport = :$PORT")" ] || return 1   # 63행
```

`ss`는 커널이 가진 소켓(통신 창구) 목록을 보여 줍니다. `-l` 리슨 중인 것만, `-t` TCP만, `-n` 숫자로, `-H` 머리글 없이. 머리글을 빼면 "출력이 비었는가"만 보면 됩니다. `sport = :15034`는 정확히 그 포트만 고르므로 `grep 15034`처럼 비슷한 숫자에 걸리지 않습니다.

`nc`(직접 접속해 보는 명령)는 이 프로그램에 해가 됩니다. 접속 대기 자리가 하나뿐이고 들어온 연결을 꺼내 가지 않아서, 세 번째 시험부터 접속에 실패했습니다.

```text
labadmin@agent-server:~$ for i in 1 2 3 4; do nc -z -w 2 127.0.0.1 15034; echo "nc $i: exit $?"; done
nc 1: exit 0
nc 2: exit 0
nc 3: exit 1
nc 4: exit 1
```

그때 `ss`로 보니 대기 자리 1개(`Send-Q 1`)에 연결 2개가 쌓여(`Recv-Q 2`) 있었습니다. 매분 `nc`로 점검했다면 점검이 장애를 만들었을 것입니다. `netstat`은 `ss`와 같은 정보를 주지만 net-tools 패키지가 따로 필요합니다. `ss`가 든 iproute2는 이 실습 서버에 준비되어 있습니다.

### 프로세스와 포트를 둘 다 보는 이유

프로세스가 있다고 서비스가 되는 것은 아닙니다. 아래는 프로그램이 떠 있지만 포트를 아직 열지 못한 순간입니다.

```text
Checking process 'agent-app-linux-x86' ... [OK] (PID: 2434)
Checking port 15034 ... [FAIL]
[ERROR] health check failed: port 15034/tcp is not listening
labadmin@agent-server:~$ echo $?
1
```

포트만 봐도 부족합니다. 다른 프로그램이 같은 포트를 차지해도 정상으로 보입니다. 둘을 나눠 두면 조치도 갈립니다. 프로세스가 없으면 앱 로그를 보고 다시 띄웁니다. 다른 프로그램이 포트를 먼저 쓰고 있으면 이 프로그램은 시작하다 끝나므로 이때도 프로세스가 없다고 나옵니다. 포트만 닫혔으면 아직 뜨는 중인지, 도중에 멈췄는지를 봅니다. 프로세스를 먼저 보는 것은, 프로세스가 없으면 이 프로그램이 포트를 열고 있을 수도 없기 때문입니다.

### 방화벽 확인 방법: `sudo -n ufw status`

`ufw status`는 관리자만 쓸 수 있습니다. `setup.sh`가 agent-admin에게 `ufw status` 하나만 비밀번호 없이 허용해 두어 그것을 씁니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin /usr/sbin/ufw status
ERROR: You need to be root to run this script
labadmin@agent-server:~$ sudo -u agent-admin sudo -n /usr/sbin/ufw status | head -1
Status: active
```

`-n`은 비밀번호를 물어야 하는 상황이면 기다리지 말고 바로 실패하라는 뜻입니다. cron에는 비밀번호를 쳐 줄 사람이 없습니다.

누구나 읽을 수 있는 `/etc/ufw/ufw.conf`만 보는 방법이 더 간단하지만, 그 파일은 "켜기로 설정했다"는 기록이지 "지금 켜져 있다"는 상태가 아닙니다. 컨테이너를 다시 켠 직후 둘이 실제로 어긋났습니다.

```text
labadmin@agent-server:~$ grep ENABLED /etc/ufw/ufw.conf; sudo ufw status
ENABLED=yes
Status: inactive
```

점검 스크립트는 커널에 올라간 실제 상태를 먼저 묻기 때문에(71행) 그때 `[WARNING] firewall inactive`를 냈습니다. 설정 파일은 권한이 없어 상태를 읽지 못했을 때만 대신 봅니다(76행). 권한 부족을 "꺼짐"으로 오해해 매분 거짓 경고가 쌓이는 일도 이렇게 막습니다.

### 로그 용량 관리 방식: 스크립트 안의 `rotate_log`

로그를 쓰기 직전에 크기를 보고, 한 줄을 더하면 10MB(10,485,760바이트)를 넘을 파일을 `monitor.log.1`로 넘깁니다. 있던 번호는 `.1`은 `.2`로, `.2`는 `.3`으로 하나씩 밀리고, 가장 오래된 `.9`는 덮어써져 사라집니다. 원본까지 세어 항상 10개 이하입니다. 로그를 한도까지 채우고 실행하는 일을 12번 반복한 결과입니다.

```text
labadmin@agent-server:~$ sudo ls -l $L | grep monitor
...
-rw-rw---- 1 agent-admin agent-core       64 Dec 23 19:21 monitor.log
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.1
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.2
...
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.9
labadmin@agent-server:~$ sudo ls $L | grep -cE '^monitor\.log(\.[0-9]+)?$'
10
```

| 비교 | `rotate_log` (채택) | logrotate |
|---|---|---|
| 검사 시점 | 한 줄 쓰기 직전, 매분 | 기본은 하루 한 번 (이 컨테이너는 `25 6 * * *`, systemd가 있는 서버는 타이머) |
| 10MB 상한 | 넘지 않음 | 다음 검사까지 넘을 수 있음 |
| 필요한 권한 | agent-admin으로 충분 | 시스템 logrotate에 맡기면 `/etc/logrotate.d`에 root 소유 설정이 필요하고, 그룹이 쓸 수 있는 로그 디렉터리라 `su` 지정이 필요 |
| 기능 | 번호 밀기만 | 압축, 날짜 이름, 순환 뒤 명령 실행 |

**번호는 큰 것부터 밀어야 합니다.** `.2`를 `.3`으로 먼저 옮긴 뒤 `.1`을 `.2`로 옮깁니다. 순서를 뒤집으면 아직 옮기지 않은 파일을 덮어써 기록이 사라집니다. 작은 파일 세 개로 두 순서를 비교하면 뒤집은 쪽에서 `old2`가 없어집니다.

```text
labadmin@agent-server:~$ cd "$(mktemp -d)"; echo now > a.log; echo old1 > a.log.1; echo old2 > a.log.2
labadmin@agent-server:~$ for n in 3 2; do mv a.log.$((n-1)) a.log.$n; done; mv a.log a.log.1; grep . a.log*
a.log.1:now
a.log.2:old1
a.log.3:old2
labadmin@agent-server:~$ cd "$(mktemp -d)"; echo now > a.log; echo old1 > a.log.1; echo old2 > a.log.2
labadmin@agent-server:~$ for n in 2 3; do mv a.log.$((n-1)) a.log.$n; done; mv a.log a.log.1; grep . a.log*
a.log.1:now
a.log.3:old1
```

logrotate는 처음에 `parent directory has insecure permissions`라며 이 로그를 건너뛰었고(종료 코드 1), 설정에 `su agent-admin agent-core`를 더하니 돌았습니다([기록](docs/worklog.md#11-로그-용량-관리)).

미션의 결과물이 용량 관리까지 한 파일에 담은 셸 스크립트이고, 이 로그를 쓰는 것도 이 스크립트 하나뿐이라 쓰는 순간에 검사하는 쪽을 골랐습니다. `mv`로 옮겨도 되는 것은 스크립트가 실행될 때마다 파일을 새로 열기 때문입니다. 여러 프로그램의 로그를 함께 관리하거나 압축이 필요하면 logrotate가 맞습니다.

## 숫자를 구하는 방법과 임계값

### 세 사용률의 계산

**CPU**: `/proc/stat` 첫 줄은 부팅 뒤 CPU가 보낸 시간의 누적값입니다. 1초 간격으로 두 번 읽어 **늘어난 몫**만 봅니다(89~93행). 한 번만 읽으면 "지금"이 아니라 부팅 뒤 전체 평균이 나옵니다.

```text
labadmin@agent-server:~$ a="$(head -1 /proc/stat)"; sleep 1; b="$(head -1 /proc/stat)"; echo "$a"; echo "$b"
cpu  40447 9380 9830 544696 11625 0 1957 790 0 0
cpu  40501 9393 9836 545018 11625 0 1959 790 0 0
labadmin@agent-server:~$ echo "$a $b" | awk '{ idle = $16+$17-$5-$6; for (i = 2; i <= 9; i++) total += $(i+11) - $i; printf "idle=%d total=%d busy=%.1f%%\n", idle, total, (total-idle)*100/total }'
idle=322 total=397 busy=18.9%
```

`(전체 397 - 쉰 시간 322) / 397 = 18.9%`입니다. 코어 하나가 1초에 100칸을 쌓으므로 코어 4개면 약 400칸이고, 397이 그 값입니다. 디스크를 기다린 시간(iowait)은 CPU가 비어 있던 시간이라 쉰 시간에 넣었습니다.

**메모리**: `(MemTotal - MemAvailable) / MemTotal`입니다(95~96행).

```text
MemTotal:       16473148 kB
MemFree:        12005228 kB
MemAvailable:   15066848 kB
```

`(16473148 - 15066848) / 16473148 = 8.5%`입니다. `MemFree`(완전히 빈 양)로 계산하면 27.1%가 되어 멀쩡한데도 임계값을 넘습니다. 리눅스는 남는 메모리를 파일 캐시로 쓰다가 필요하면 바로 돌려주기 때문입니다. `MemAvailable`은 그렇게 돌려받을 몫까지 더한 값입니다.

**디스크**: `df -P /`의 `Capacity` 칸입니다(98행). `/`는 루트 파티션, 즉 운영체제가 놓인 저장 공간입니다.

```text
Filesystem     1024-blocks     Used Available Capacity Mounted on
overlay          264212084 19826680  52307716      28% /
```

`Used / (Used + Available) = 19826680 / 72134396 = 27.5%`를 올려 28%입니다. 전체 크기(1024-blocks)로 나누지 않는 것은, 그 안에 일반 계정이 쓸 수 없는 예약 공간이 들어 있기 때문입니다.

### 임계값 세 개가 뜻하는 것

**CPU 20% 초과**는 측정한 1초 동안 코어 4개 가운데 0.8개 분량보다 많이 일했다는 뜻입니다. 계산할 일이 몰렸다는 신호이고, 100%에 가까워지면 일이 줄을 서서 응답이 느려집니다. 순간적으로 튀는 값이라 한 번 넘은 것은 사고가 아니고, 여러 분 이어지는지를 봐야 합니다. 이 서버에서는 제공 프로그램이 주기적으로 코어를 쓰기 때문에 혼자서도 가끔 넘습니다.

**메모리 10% 초과**는 약 16GB 중 1.6GB 넘게 쓰여 바로 내줄 수 있는 양이 줄었다는 뜻입니다. 메모리가 바닥나면 커널이 프로세스를 골라 강제로 끝냅니다(OOM killer). 이 서버는 스왑(디스크를 메모리처럼 쓰는 공간)이 0이라 느려지는 단계 없이 갑자기 죽을 수 있습니다. 그래서 조금씩 계속 오르는 모양이 더 위험합니다. 10%는 메모리가 작은 서버라면 아무 일이 없어도 넘는 낮은 값입니다.

**디스크 80% 초과**는 쓸 수 있는 공간이 1/5보다 적게 남았다는 뜻입니다. 가득 차면 로그와 데이터 쓰기가 실패합니다. CPU와 메모리는 부하가 끝나면 내려가지만 디스크는 누가 지우기 전에는 내려가지 않습니다. 그래서 한 번만 넘어도 조치할 일이고, 80%는 가득 차기 전에 치울 시간을 버는 값입니다.

## 보너스

### 보너스 1. 요약 리포트

`report.sh`는 `monitor.log`와 번호 파일, 보관소의 압축 파일까지 모두 읽어 세 사용률의 평균, 최대, 최소, 표본 수를 한 화면에 보여 줍니다. 시작과 끝 시각을 주면 그 구간만 봅니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin "$AGENT_HOME/bin/report.sh" "2026-12-23 19:20"
====== MONITOR REPORT ======
Period  : 2026-12-23 19:20:01 ~ 2026-12-23 19:38:01
Samples : 16 (skipped lines: 0)
Minutes : 15 of 19 recorded, 4 missing

ITEM   AVG(%)   MAX(%)   MIN(%)  SAMPLES   MAX AT
CPU       12.2     30.3      2.5       16   2026-12-23 19:24:01
MEM        9.1     11.1      7.4       16   2026-12-23 19:24:01
DISK      28.4     29.0     28.0       16   2026-12-23 19:21:01
labadmin@agent-server:~$ echo $?
0
```

이 표를 읽으면 이런 판단을 할 수 있습니다. 평균 12.2%, 최대 30.3%라면 CPU는 여유가 있습니다. 가끔 20%를 넘는다고 서버를 늘릴 일이 아니라 임계값을 다시 정할 일입니다. 또 19분 가운데 4분이 비었으니 그 분을 다른 파일에서 찾습니다. 세 분은 프로그램이 멈춘 때라 `monitor-warn.log`에 `[ERROR]`가 있었고([worklog 16](docs/worklog.md#16-아무도-보지-않는-사이-멈춘-경우)), 한 분은 권한 문제로 스크립트가 시작조차 못 해 `cron-error.log`에만 이유가 있었습니다([worklog 13](docs/worklog.md#13-권한-조건-시험)).

### 보너스 2. 시간 기준 보존 정책

`archive.sh`는 하루 한 번 cron이 실행합니다(`10 0 * * *`, 매일 0시 10분). 마지막 기록이 7일을 넘긴 번호 파일을 압축해 `/var/log/agent-app/archive/`로 옮기고, 30일을 넘긴 압축 파일을 지웁니다. 쓰고 있는 `monitor.log`도 첫 줄이 7일보다 오래되면 번호 파일로 넘깁니다. 그러지 않으면 10MB가 차는 약 114일 동안 오래된 줄이 계속 남습니다. 판정은 줄이 아니라 파일 단위라서, `monitor.log`의 앞쪽 줄은 압축되기까지 2주 안팎이 걸립니다.

파일의 수정 시각을 6일, 8일, 29일, 31일 전으로 바꿔 시험했습니다. 7일이 지난 두 개만 압축되고 30일이 지난 한 개만 지워졌습니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin "$A"; echo $?
[2026-12-23 19:25:08] [INFO] archived monitor.log.2 -> monitor-20261215-192507.log.gz
[2026-12-23 19:25:08] [INFO] archived monitor-warn.log.1 -> monitor-warn-20261215-192507.log.gz
[2026-12-23 19:25:08] [INFO] deleted monitor-31-days.log.gz
[2026-12-23 19:25:08] [INFO] done: archived=2 deleted=1 failed=0
0
```

| 예외 | 결과 |
|---|---|
| 보관소가 없음 | 만들고 계속. `[INFO] created /var/log/agent-app/archive` |
| 대상이 0개 | 정상 종료 0. `[INFO] done: archived=0 deleted=0 failed=0` |
| 쓸 권한이 없음 | 아무 파일도 건드리지 않고 1. `[ERROR] no permission on /var/log/agent-app/archive (account: agent-admin)` |
| 로그 디렉터리가 없음 | 1. `[ERROR] log directory not found: /var/log/agent-app` |

원본은 압축본이 완성된 뒤에만 지웁니다. 압축이 중간에 실패하게 만들어 보니 원본이 그대로 남고 종료 코드 1로 끝났습니다.

## 한계와 설계가 바뀔 때

### 1분 간격 점검의 한계

- **최대 약 1분은 모릅니다.** `19:12:02`에 죽었다면 `19:13:01`에야 압니다. 죽었다가 다음 점검 전에 살아나면 `[ERROR]`가 남지 않습니다. 다만 로그의 PID가 바뀐 것으로 재시작을 알아낼 수 있습니다.
- **CPU는 60초 중 1초만 잽니다.** 그 사이에 튄 부하는 보이지 않습니다. 간격을 줄이려면 cron(최소 1분)이 아니라 상주 프로그램이나 systemd 타이머가 필요하고, 그만큼 로그와 점검 비용이 늘어납니다.
- **"리슨 중"은 "대답함"이 아닙니다.** 프로그램을 멈춰 세워도(`STAT`의 `T`) 포트는 커널이 들고 있어 정상으로 나왔습니다([worklog 4](docs/worklog.md#4-포트만-닫힌-상태)). 이것까지 잡으려면 상태 확인용 요청을 보내고 정해진 시간 안에 답이 오는지 봐야 합니다. 이 프로그램은 연결을 꺼내 가지 않아 그 방법을 쓸 수 없습니다.

### 감시하는 쪽이 멈추면

서버를 다시 켜니 cron이 돌지 않아 65초가 지나도 로그가 늘지 않았습니다. 아무 오류도 나오지 않는다는 점이 문제입니다([worklog 17](docs/worklog.md#17-서버를-다시-켠-뒤)).

"기록이 없다"를 이상으로 보는 눈이 서버 밖에 있어야 합니다. 예를 들어 다른 서버가 몇 분 동안 새 줄이 없으면 알리게 합니다. 점검이 다시 돌기 시작한 뒤라면 `report.sh`의 `missing`으로 빠진 분을 셀 수 있습니다. 이 컨테이너에는 부팅 때 서비스를 켜 주는 systemd가 없어서 생긴 일이고, 보통의 Ubuntu 서버에서는 cron이 부팅 때 함께 켜집니다.

### 새 로그 줄이 없을 때 원인 구분

`monitor.log`가 늘지 않는다는 증상은 같아도 남는 흔적이 다릅니다. 위에서부터 확인합니다.

| 확인한 것 | 원인 | 다음에 볼 곳 |
|---|---|---|
| syslog에 그 분의 `CMD` 줄이 없음 | cron이 안 돌거나 등록이 없음 | `service cron status`, `crontab -l` |
| `CMD` 줄이 있고 경고 파일에 그 시각의 `[ERROR]`가 있음 | 서비스가 멈춤 (점검은 정상 동작) | `[ERROR]` 문구로 프로세스인지 포트인지 구분 |
| `CMD` 줄이 있는데 `[ERROR]`가 없음 | 스크립트가 시작하지 못했거나 파일에 쓰지 못함 | `cron-error.log`, 파일 권한, `df` |

`cron-error.log`는 `2>`로 매분 새로 쓰므로 **마지막 실행의 오류만** 남습니다. 지난 오류까지 보려면 `2>>`로 바꾸고 이 파일도 크기를 관리해야 합니다.

### 디스크가 가득 차거나 로그를 못 쓰면

로그 파일을 항상 "공간 없음"을 돌려주는 `/dev/full`로 바꿔 시험했습니다. `monitor.log`를 못 쓰면 종료 코드 1입니다.

```text
/home/agent-admin/agent-app/bin/monitor.sh: line 188: printf: write error: No space left on device
[ERROR] cannot write /var/log/agent-app/monitor.log
```

**경고 파일만** 못 쓰면 다릅니다. 방화벽을 끈 상태에서 `record`(130행)의 쓰기가 실패했지만 점검은 계속됐고 종료 코드는 0이었습니다. 이때 경고는 파일에 남지 않고 stderr에만 흔적이 있습니다.

```text
/home/agent-admin/agent-app/bin/monitor.sh: line 130: printf: write error: No space left on device
exit 0
```

경고를 못 남겨도 측정값 한 줄은 남기려고 멈추지 않는 구조입니다. 경고 유실까지 실패로 보려면 `record`에서 실패를 변수에 적어 두고 마지막에 `exit 1`로 끝내야 합니다. 디스크가 가득 차면 `cron-error.log`도 비어 있을 수 있으므로, 이 상황은 서버 밖에서 "새 줄이 없음"을 감시해야 확실히 압니다.

### 서버가 여러 대가 되면

| 문제 | 바꿀 것 |
|---|---|
| 서버마다 손으로 복사하면 판본이 달라짐 | Ansible 같은 배포 도구로 같은 파일과 crontab을 나눠 줌 |
| 임계값이 서버마다 다름 (메모리 16GB와 2GB의 10%는 다름) | 22~31행의 값을 설정 파일로 빼고 스크립트는 그대로 둠 |
| 로그가 흩어져 서버마다 들어가 봐야 함 | 로그 줄에 호스트 이름을 넣고 rsyslog 등으로 한곳에 모음 |
| 경고 파일을 아무도 안 봄 | Prometheus와 Alertmanager처럼 숫자를 모으고 알림까지 보내는 도구로 옮김 |

### 이렇게 바뀌면 어디를 고치나

| 바뀌는 조건 | 고칠 곳 |
|---|---|
| 포트나 임계값이 바뀜 | 25~28행 |
| 감시할 프로그램이 여러 개 | 이름과 포트를 배열로 두고 139~150행을 반복문으로. 로그 줄도 프로그램마다 한 줄 |
| 방화벽 꺼짐도 실패로 봐야 함 (예: 외부 공개 서버) | 156행 뒤에 `exit 1`. `check_firewall`은 그대로 |
| 경고를 메신저로 받고 싶음 | `record`(125~131행) 한 곳에 보내는 명령을 더함 |
| 로그 형식이 바뀜 | 188행과 `report.sh`의 정규식을 함께. 한쪽만 바꾸면 리포트의 `skipped lines`가 늘어남 |
| 점검이 1분보다 오래 걸리거나 손 실행이 cron과 겹침 | 지금은 잠금이 없음. 10MB 경계에서 둘이 동시에 번호를 밀면 번호 파일이 덮어써져 사라질 수 있음. 스크립트 앞에서 `flock`으로 한 번에 하나만 돌게 함 |
