# 수행 내역서

요구사항마다 실행한 명령과 그 출력을 정리한 문서입니다. 출력 블록은 터미널에 찍힌 글자 그대로이고, `...`은 중간 줄을 줄인 자리입니다. 스크립트 설명과 선택 이유의 자세한 글은 [README](../README.md)에 있습니다.

- 모든 기록은 2026-12-23 저녁(KST), 같은 서버 한 대에서 남겼습니다.
- 프롬프트의 `labadmin`은 sudo를 쓸 수 있는 일반 계정입니다. 관제 스크립트는 권한 시험을 빼면 모두 `sudo -u agent-admin`(그 계정으로 실행) 또는 agent-admin의 cron으로 돌렸습니다.
- `echo $?`는 바로 앞 명령의 종료 코드(프로그램이 끝나며 남기는 숫자, 0이 성공)를 보여 줍니다.

## 미션이 요구한 증거의 위치

| 증거 항목 | 위치 |
|---|---|
| 스크립트 경로, 소유자, 그룹, 실행 권한 | [1. 스크립트 배치와 권한](#1-스크립트-배치와-권한) |
| 정상, 종료, 방화벽 꺼짐, CPU 부하에서 달라진 종료 코드와 콘솔 | [2](#2-정상-상태), [3](#3-애플리케이션-종료-상태), [4](#4-포트만-닫힌-상태), [5](#5-방화벽-비활성-상태), [6](#6-cpu-부하-상태) |
| 방화벽이 꺼져도 경고만 남고 끝까지 가는 화면 | [5. 방화벽 비활성 상태](#5-방화벽-비활성-상태) |
| CPU 임계값 경고가 기록된 콘솔 출력 | [6. CPU 부하 상태](#6-cpu-부하-상태) |
| 지정 포맷 로그 누적 | [8. 로그 포맷과 누적](#8-로그-포맷과-누적) |
| cron 등록과 1분 뒤 로그 증가 | [9. cron 등록과 자동 실행](#9-cron-등록과-자동-실행) |
| 용량 관리 설정과 동작 방식 | [11. 로그 용량 관리](#11-로그-용량-관리) |
| 프로세스와 포트 확인 명령, 선택 이유 | [12. 점검 명령을 고른 이유](#12-점검-명령을-고른-이유) |
| 임계값 3종의 뜻 | [7. 메모리와 디스크 임계값](#7-메모리와-디스크-임계값) |
| 보너스 1, 2 | [14](#14-보너스-1-요약-리포트), [15](#15-보너스-2-보존-정책) |
| 멈춘 시각을 로그로 찾기, 재부팅 뒤 | [16](#16-아무도-보지-않는-사이-멈춘-경우), [17](#17-서버를-다시-켠-뒤) |

## 0. 실습 서버 준비

실습 서버는 Docker 컨테이너 1대입니다. 이미지 `ubuntu:22.04`에 sudo, procps, acl, iproute2, ufw, cron, logrotate 같은 도구를 더했고 `--init --cap-add NET_ADMIN` 옵션으로 띄웠습니다. `NET_ADMIN`은 컨테이너 안에서 방화벽 규칙을 커널에 올리는 데 필요합니다. cron 실행 기록이 `/var/log/syslog`에 남도록 rsyslog를 더했고, 시간대는 KST로 맞췄습니다.

```text
labadmin@agent-server:~$ uname -m; nproc; grep PRETTY_NAME /etc/os-release; date '+%F %T %Z'; ps -p 1 -o pid,comm,args
x86_64
4
PRETTY_NAME="Ubuntu 22.04.5 LTS"
2026-12-23 19:03:38 KST
    PID COMMAND         COMMAND
      1 docker-init     /sbin/docker-init -- sleep infinity
```

제공된 `setup.sh`로 그룹, 계정, 디렉터리, 방화벽, cron, 애플리케이션을 한 번에 준비했습니다.

```text
labadmin@agent-server:~/lab$ sudo bash setup.sh
[1/7] 필요한 패키지
[2/7] 그룹 2개와 계정 3개
[3/7] 기준 디렉토리와 권한
[4/7] 시험 키 파일과 환경 변수 4종
[5/7] 실행 파일 복사
[6/7] 방화벽 (UFW)
Status: active
[6.5/7] cron 서비스
[7/7] 애플리케이션 실행 (agent-admin)
  포트 15034 리슨 중. 실행 로그: /tmp/agent-app.log
준비 끝. 새 셸을 열면 환경 변수 4종이 읽힌다. 확인: id agent-admin / env | grep AGENT_ / tail -3 /tmp/agent-app.log
labadmin@agent-server:~/lab$ echo $?
0
labadmin@agent-server:~/lab$ id agent-admin; id agent-dev; id agent-test
uid=1001(agent-admin) gid=1003(agent-admin) groups=1003(agent-admin),1001(agent-common),1002(agent-core)
uid=1002(agent-dev) gid=1004(agent-dev) groups=1004(agent-dev),1001(agent-common),1002(agent-core)
uid=1003(agent-test) gid=1005(agent-test) groups=1005(agent-test),1001(agent-common)
labadmin@agent-server:~/lab$ sudo ufw status
Status: active

To                         Action      From
--                         ------      ----
20022/tcp                  ALLOW       Anywhere                  
15034/tcp                  ALLOW       Anywhere                  

labadmin@agent-server:~/lab$ ps -o pid,args -C cron; pgrep -a rsyslogd
    PID COMMAND
    736 /usr/sbin/cron -P
482 rsyslogd
labadmin@agent-server:~/lab$ grep READY /tmp/agent-app.log
Agent READY
labadmin@agent-server:~/lab$ ps -eo pid,ppid,user,comm,args | grep '[a]gent-app-linux'
    739       1 root     sudo            sudo -u agent-admin env AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys nohup /home/agent-admin/agent-app/agent-app-linux-x86
    741     739 root     sudo            sudo -u agent-admin env AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys nohup /home/agent-admin/agent-app/agent-app-linux-x86
    742     741 agent-a+ agent-app-linux /home/agent-admin/agent-app/agent-app-linux-x86
    743     742 agent-a+ agent-app-linux /home/agent-admin/agent-app/agent-app-linux-x86
```

마지막 출력에서 애플리케이션 프로세스는 `agent-a+`(agent-admin) 계정의 742번과 743번입니다. 그 위 두 줄은 프로그램을 대신 띄운 `sudo` 자신입니다. 명령줄에 프로그램 이름이 들어 있어 이름만으로 찾으면 함께 잡힙니다. 이 점이 [12번](#12-점검-명령을-고른-이유)에서 중요해집니다.

## 1. 스크립트 배치와 권한

`$AGENT_HOME/bin`을 만들고 `install`로 복사, 소유자, 그룹, 권한을 한 번에 정했습니다.

```text
labadmin@agent-server:~$ env | grep ^AGENT_ | sort
AGENT_HOME=/home/agent-admin/agent-app
AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys
AGENT_PORT=15034
AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files
labadmin@agent-server:~$ cd ~/lab
labadmin@agent-server:~/lab$ bash -n monitor.sh && echo "문법 이상 없음"; shellcheck monitor.sh report.sh archive.sh && echo "shellcheck 지적 없음"
문법 이상 없음
shellcheck 지적 없음
labadmin@agent-server:~/lab$ sudo install -d -o agent-dev -g agent-core -m 751 "$AGENT_HOME/bin"
labadmin@agent-server:~/lab$ sudo install -o agent-dev -g agent-core -m 750 monitor.sh "$AGENT_HOME/bin/monitor.sh"
labadmin@agent-server:~/lab$ ls -l "$AGENT_HOME/bin/monitor.sh"
-rwxr-x--- 1 agent-dev agent-core 10003 Dec 23 19:03 /home/agent-admin/agent-app/bin/monitor.sh
labadmin@agent-server:~/lab$ stat -c '%U:%G %a %n' "$AGENT_HOME/bin/monitor.sh"
agent-dev:agent-core 750 /home/agent-admin/agent-app/bin/monitor.sh
labadmin@agent-server:~/lab$ namei -l "$AGENT_HOME/bin/monitor.sh"
f: /home/agent-admin/agent-app/bin/monitor.sh
drwxr-xr-x root        root        /
drwxr-xr-x root        root        home
drwxr-x--x agent-admin agent-admin agent-admin
drwxr-x--x agent-admin agent-core  agent-app
drwxr-x--x agent-dev   agent-core  bin
-rwxr-x--- agent-dev   agent-core  monitor.sh
labadmin@agent-server:~/lab$ date '+%F %T'
2026-12-23 19:03:45
labadmin@agent-server:~/lab$ sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" > /dev/null
labadmin@agent-server:~/lab$ echo $?
0
labadmin@agent-server:~/lab$ sudo -u agent-test "$AGENT_HOME/bin/monitor.sh"
sudo: unable to execute /home/agent-admin/agent-app/bin/monitor.sh: Permission denied
labadmin@agent-server:~/lab$ echo $?
1
```

- `-rwxr-x--- agent-dev agent-core`: 주인(agent-dev)은 읽기, 쓰기, 실행, 그룹(agent-core)은 읽기와 실행, 그 밖은 아무것도 못 합니다. 숫자로 750입니다.
- agent-admin은 agent-core 소속이라 실행됐고(종료 코드 0), agent-test는 소속이 아니라 `Permission denied`로 막혔습니다.
- `namei -l`은 파일까지 가는 길의 권한을 한 칸씩 보여 줍니다. 길에 있는 모든 디렉터리에 `x`(지나가기)가 있어야 파일에 닿습니다.

## 2. 정상 상태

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
labadmin@agent-server:~$ sudo tail -3 /var/log/agent-app/monitor.log
[2026-12-23 19:16:08] PID:2434 CPU:31.9% MEM:9.5% DISK_USED:28%
[2026-12-23 19:16:12] PID:2434 CPU:32.9% MEM:9.2% DISK_USED:28%
[2026-12-23 19:16:22] PID:2434 CPU:5.8% MEM:8.6% DISK_USED:28%
```

프로세스, 포트, 방화벽이 모두 `[OK]`이고 세 사용률이 임계값 아래라 경고가 없습니다. 종료 코드는 0이고, 콘솔의 값(5.8%, 8.6%, 28%)이 같은 시각의 로그 줄에 그대로 들어갔습니다.

서비스가 정상이어도 사용률 경고는 나올 수 있습니다. 아래는 같은 서버에서 10분 먼저 실행한 결과입니다. 점검은 모두 `[OK]`이고 종료 코드도 0이지만, 호스트가 바쁜 때라 경고 두 줄이 붙었습니다.

```text
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:06:11
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 742)
Checking port 15034 ... [OK]
[STATUS CHECK]
Checking firewall ... [OK]
[RESOURCE MONITORING]
CPU Usage  : 28.4%
MEM Usage  : 16.5%
DISK Used  : 28%
[WARNING] CPU threshold exceeded (28.4% > 20%)
[WARNING] MEM threshold exceeded (16.5% > 10%)
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
```

`/proc/stat`과 `/proc/meminfo`는 컨테이너 하나가 아니라 **컨테이너를 올린 호스트 전체**의 값입니다. 그래서 같은 호스트의 다른 작업이 이 숫자에 섞입니다. 제공 프로그램도 스스로 부하를 올렸다 내리기를 반복하므로 CPU가 20%를 넘는 분이 가끔 있습니다.

```text
labadmin@agent-server:~$ sudo grep -m 1 Cycle /var/log/agent-app/agent_app.log; sudo grep -E 'Occupy core' /var/log/agent-app/agent_app.log | sed -n '1p;5p;10p'
2026-12-23 19:03:39,453 [INFO]    > Cycle: 0 -> 256MB/Lv10 -> 0
2026-12-23 19:03:39,459 [INFO] [CPU] Occupy core for 1s (Level 1)
2026-12-23 19:03:53,495 [INFO] [CPU] Occupy core for 5s (Level 5)
2026-12-23 19:04:23,539 [INFO] [CPU] Occupy core for 5s (Level 10)
```

## 3. 애플리케이션 종료 상태

프로그램을 `pkill`로 종료한 뒤 점검했습니다.

```text
labadmin@agent-server:~$ APP="$AGENT_HOME/agent-app-linux-x86"
labadmin@agent-server:~$ pgrep -af "^$APP"; ss -ltn 'sport = :15034' | cat
1200 /home/agent-admin/agent-app/agent-app-linux-x86
1201 /home/agent-admin/agent-app/agent-app-linux-x86
State  Recv-Q Send-Q Local Address:Port  Peer Address:PortProcess
LISTEN 0      1            0.0.0.0:15034      0.0.0.0:*          
labadmin@agent-server:~$ sudo pkill -f "^$APP"; sleep 1
labadmin@agent-server:~$ pgrep -af "^$APP"; ss -ltn 'sport = :15034' | cat
State Recv-Q Send-Q Local Address:Port Peer Address:PortProcess
labadmin@agent-server:~$ sudo wc -l /var/log/agent-app/monitor.log
23 /var/log/agent-app/monitor.log
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:11:32
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [FAIL]
[ERROR] health check failed: process 'agent-app-linux-x86' is not running
labadmin@agent-server:~$ echo $?
1
labadmin@agent-server:~$ sudo wc -l /var/log/agent-app/monitor.log
23 /var/log/agent-app/monitor.log
labadmin@agent-server:~$ sudo tail -1 /var/log/agent-app/monitor-warn.log
[2026-12-23 19:11:32] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
```

- 경고 문구와 함께 종료 코드 1로 끝났습니다.
- `monitor.log`는 앞뒤 모두 23줄입니다. 실패로 끝난 실행은 일반 점검 로그를 남기지 않습니다.
- 경고 파일에는 무엇이 비정상인지 한 줄이 남았습니다.

그대로 1분을 더 두었더니, 매분 도는 cron도 같은 실패를 스스로 기록했습니다(`19:12:01`).

```text
labadmin@agent-server:~$ sleep 60; date '+%F %T'
2026-12-23 19:12:33
labadmin@agent-server:~$ sudo tail -2 /var/log/agent-app/monitor-warn.log
[2026-12-23 19:11:32] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
[2026-12-23 19:12:01] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
labadmin@agent-server:~$ sudo tail -2 /var/log/agent-app/monitor.log
[2026-12-23 19:10:42] PID:1200 CPU:10.4% MEM:6.2% DISK_USED:28%
[2026-12-23 19:11:01] PID:1200 CPU:4.2% MEM:6.5% DISK_USED:28%
```

미션이 준 명령으로 다시 띄워 원래 상태로 돌렸습니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin env AGENT_HOME="$AGENT_HOME" AGENT_PORT="$AGENT_PORT" \
>   AGENT_UPLOAD_DIR="$AGENT_UPLOAD_DIR" AGENT_KEY_PATH="$AGENT_KEY_PATH" \
>   nohup "$AGENT_HOME/agent-app-linux-x86" > /tmp/agent-app.log 2>&1 &
[1] 2332
labadmin@agent-server:~$ sleep 4; grep READY /tmp/agent-app.log
Agent READY
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:12:38
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 2334)
Checking port 15034 ... [OK]
[STATUS CHECK]
Checking firewall ... [OK]
[RESOURCE MONITORING]
CPU Usage  : 3.7%
MEM Usage  : 6.5%
DISK Used  : 28%
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
```

## 4. 포트만 닫힌 상태

프로세스는 있는데 포트가 안 열린 상태입니다. 프로그램은 시작한 뒤 포트를 열기까지 시간이 조금 걸립니다. 그 사이에 `kill -STOP`(멈춰 세우기)을 보내 이 상태를 붙잡았습니다. `STAT` 칸의 `T`가 멈춤 표시이고, 리슨 중인 소켓 목록은 비어 있습니다.

```text
labadmin@agent-server:~$ APP="$AGENT_HOME/agent-app-linux-x86"
labadmin@agent-server:~$ sudo pkill -f "^$APP"; sleep 1
labadmin@agent-server:~$ sudo -u agent-admin env AGENT_HOME="$AGENT_HOME" AGENT_PORT="$AGENT_PORT" \
>   AGENT_UPLOAD_DIR="$AGENT_UPLOAD_DIR" AGENT_KEY_PATH="$AGENT_KEY_PATH" \
>   nohup "$AGENT_HOME/agent-app-linux-x86" > /tmp/agent-app.log 2>&1 & \
>   until pgrep -f "^$APP" > /dev/null; do sleep 0.01; done; sudo pkill -STOP -f "^$APP"
[1] 2430

[1]+  Stopped                 sudo -u agent-admin env AGENT_HOME="$AGENT_HOME" AGENT_PORT="$AGENT_PORT" AGENT_UPLOAD_DIR="$AGENT_UPLOAD_DIR" AGENT_KEY_PATH="$AGENT_KEY_PATH" nohup "$AGENT_HOME/agent-app-linux-x86" > /tmp/agent-app.log 2>&1
labadmin@agent-server:~$ sleep 1; ps -o pid,stat,args -p "$(pgrep -d, -f "^$APP")"; ss -ltn 'sport = :15034' | cat
    PID STAT COMMAND
   2434 T    /home/agent-admin/agent-app/agent-app-linux-x86
State Recv-Q Send-Q Local Address:Port Peer Address:PortProcess
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:13:13
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 2434)
Checking port 15034 ... [FAIL]
[ERROR] health check failed: port 15034/tcp is not listening
labadmin@agent-server:~$ echo $?
1
labadmin@agent-server:~$ sudo tail -1 /var/log/agent-app/monitor-warn.log
[2026-12-23 19:13:13] [ERROR] health check failed: port 15034/tcp is not listening
```

프로세스 점검은 `[OK]`인데 포트 점검이 `[FAIL]`이라 종료 코드 1로 끝났습니다. 프로세스만 봤다면 정상으로 잘못 판정했을 상황입니다. 다시 움직이게 하니(`-CONT`) 포트가 열리고 정상으로 돌아왔습니다.

```text
labadmin@agent-server:~$ sudo pkill -CONT -f "^$APP"; sleep 4; ss -ltn 'sport = :15034' | cat
State  Recv-Q Send-Q Local Address:Port  Peer Address:PortProcess
LISTEN 0      1            0.0.0.0:15034      0.0.0.0:*          
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
...
Checking process 'agent-app-linux-x86' ... [OK] (PID: 2434)
Checking port 15034 ... [OK]
...
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
```

반대로 포트를 **이미 연 뒤에** 멈춰 세우면 비정상으로 잡히지 않습니다. 미션 안내의 "kill -STOP으로는 비정상 상태가 되지 않음"이 이 경우입니다. 프로세스는 목록에 남아 있고, 리슨 상태는 커널이 들고 있기 때문입니다.

```text
    PID STAT COMMAND
   1200 T    /home/agent-admin/agent-app/agent-app-linux-x86
   1201 TN   /home/agent-admin/agent-app/agent-app-linux-x86
...
2026-12-23 19:08:12
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 1200)
Checking port 15034 ... [OK]
[STATUS CHECK]
Checking firewall ... [OK]
[RESOURCE MONITORING]
CPU Usage  : 8.0%
MEM Usage  : 4.7%
DISK Used  : 28%
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
```

## 5. 방화벽 비활성 상태

먼저 일반 계정이 방화벽 상태를 읽을 수 있는 방법을 확인했습니다. `ufw status`는 관리자만 쓸 수 있지만, `setup.sh`가 agent-admin에게 이 명령 하나만 비밀번호 없이 허용해 두었습니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin /usr/sbin/ufw status
ERROR: You need to be root to run this script
labadmin@agent-server:~$ sudo -u agent-admin sudo -n /usr/sbin/ufw status | head -1
Status: active
labadmin@agent-server:~$ sudo ls -l /etc/sudoers.d/agent-admin /etc/ufw/ufw.conf; sudo cat /etc/sudoers.d/agent-admin; grep ENABLED /etc/ufw/ufw.conf
-r--r----- 1 root root  54 Dec 23 19:03 /etc/sudoers.d/agent-admin
-rw-r--r-- 1 root root 313 Dec 23 19:03 /etc/ufw/ufw.conf
agent-admin ALL=(root) NOPASSWD: /usr/sbin/ufw status
ENABLED=yes
```

방화벽을 끄고 점검했습니다.

```text
labadmin@agent-server:~$ sudo ufw disable
Firewall stopped and disabled on system startup
labadmin@agent-server:~$ grep ENABLED /etc/ufw/ufw.conf
ENABLED=no
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:08:37
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 1200)
Checking port 15034 ... [OK]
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
labadmin@agent-server:~$ sudo tail -1 /var/log/agent-app/monitor.log
[2026-12-23 19:08:37] PID:1200 CPU:27.9% MEM:6.5% DISK_USED:28%
labadmin@agent-server:~$ sudo grep firewall /var/log/agent-app/monitor-warn.log
[2026-12-23 19:08:37] [WARNING] firewall inactive
```

`[WARNING] firewall inactive`가 콘솔과 경고 파일에 남았고, 스크립트는 멈추지 않고 자원 수집과 로그 기록까지 마친 뒤 0으로 끝났습니다. 확인한 뒤 다시 켰습니다.

```text
labadmin@agent-server:~$ sudo ufw --force enable
Firewall is active and enabled on system startup
labadmin@agent-server:~$ sudo ufw status | head -1
Status: active
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" | grep firewall
2026-12-23 19:08:40
Checking firewall ... [OK]
```

## 6. CPU 부하 상태

`yes > /dev/null`은 쉬지 않고 글자를 찍어 CPU 코어 하나를 다 쓰는 명령입니다. 코어가 4개인 서버라 하나가 25%입니다. 먼저 하나를 돌리니 다른 작업과 합쳐 30.2%였고, 세 개를 더해 네 코어를 모두 채웠습니다. 코어가 8개라면 하나가 12.5%라 혼자서는 20%를 넘지 못합니다.

```text
labadmin@agent-server:~$ nproc
4
labadmin@agent-server:~$ yes > /dev/null &
[1] 1853
labadmin@agent-server:~$ sleep 1; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" | grep CPU
CPU Usage  : 30.2%
[WARNING] CPU threshold exceeded (30.2% > 20%)
labadmin@agent-server:~$ for i in 2 3 4; do yes > /dev/null & done
[2] 1888
[3] 1889
[4] 1890
labadmin@agent-server:~$ sleep 1; date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:09:23
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 1200)
Checking port 15034 ... [OK]
[STATUS CHECK]
Checking firewall ... [OK]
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

CPU가 99.8%가 되어 경고가 콘솔과 경고 파일에 남았습니다. 종료 코드는 0입니다. 부하를 멈추자 3.7%로 돌아왔습니다.

```text
labadmin@agent-server:~$ kill %1 %2 %3 %4; wait
[1]   Terminated              yes > /dev/null
labadmin@agent-server:~$ pgrep -c yes; uptime
0
 19:09:25 up 18 min,  0 users,  load average: 0.94, 0.88, 0.51
labadmin@agent-server:~$ sleep 1; date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" | grep CPU
2026-12-23 19:09:26
CPU Usage  : 3.7%
```

## 7. 메모리와 디스크 임계값

메모리는 Python으로 2,000MB를 잡아 넘겼습니다. 다른 두 값은 임계값 아래라 메모리 경고만 나왔습니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" | grep MEM
MEM Usage  : 5.6%
labadmin@agent-server:~$ python3 -c "import time; block = b'x' * (2000 * 1024 * 1024); time.sleep(12)" &
[1] 2044
labadmin@agent-server:~$ sleep 5; free -m
               total        used        free      shared  buff/cache   available
Mem:           16087        2635       10521          16        2930       13133
Swap:              0           0           0
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:10:17
...
[RESOURCE MONITORING]
CPU Usage  : 19.4%
MEM Usage  : 18.4%
DISK Used  : 28%
[WARNING] MEM threshold exceeded (18.4% > 10%)
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
labadmin@agent-server:~$ sudo grep MEM /var/log/agent-app/monitor-warn.log | tail -1
[2026-12-23 19:10:17] [WARNING] MEM threshold exceeded (18.4% > 10%)
```

디스크는 40GB짜리 파일을 만들어 넘겼습니다. `fallocate`는 디스크 공간을 실제로 차지하되 내용은 쓰지 않는 명령이라 바로 끝납니다. 확인 뒤 파일을 지웠습니다.

```text
labadmin@agent-server:~$ df -h /
Filesystem      Size  Used Avail Use% Mounted on
overlay         252G   19G   51G  28% /
labadmin@agent-server:~$ fallocate -l 40G ~/fill.img; ls -lh ~/fill.img; df -h /
-rw-rw-rw- 1 labadmin labadmin 40G Dec 23 19:10 /home/labadmin/fill.img
Filesystem      Size  Used Avail Use% Mounted on
overlay         252G   59G   11G  86% /
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
2026-12-23 19:10:41
...
[RESOURCE MONITORING]
CPU Usage  : 7.7%
MEM Usage  : 6.2%
DISK Used  : 86%
[WARNING] DISK threshold exceeded (86% > 80%)
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
labadmin@agent-server:~$ rm ~/fill.img; df -h /
Filesystem      Size  Used Avail Use% Mounted on
overlay         252G   19G   51G  28% /
labadmin@agent-server:~$ sudo grep DISK /var/log/agent-app/monitor-warn.log
[2026-12-23 19:10:41] [WARNING] DISK threshold exceeded (86% > 80%)
labadmin@agent-server:~$ date '+%F %T'; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" | grep DISK
2026-12-23 19:10:42
DISK Used  : 28%
```

### 임계값 세 개의 뜻

| 임계값 | 이 서버에서의 크기 | 넘었다는 말의 뜻 |
|---|---|---|
| CPU 20% 초과 | 코어 4개 중 약 0.8개 | 측정한 1초 동안 계산할 일이 평소보다 많았다. 계속되면 응답이 느려진다 |
| 메모리 10% 초과 | 약 16GB 중 1.6GB | 바로 내줄 수 있는 메모리가 줄었다. 바닥나면 커널이 프로세스를 강제로 끝낸다 |
| 디스크 80% 초과 | 쓸 수 있는 공간의 1/5만 남음 | 로그와 데이터를 쓸 자리가 줄었다. 가득 차면 쓰기가 실패한다 |

셋 다 "지금 멈췄다"가 아니라 "이대로 가면 위험하다"는 신호라서 경고로 두었습니다. CPU와 메모리는 부하가 끝나면 내려가지만, 디스크는 누가 지우기 전에는 내려가지 않습니다. 자세한 설명은 [README](../README.md#임계값-세-개가-뜻하는-것)에 있습니다.

## 8. 로그 포맷과 누적

cron을 등록하고 34분이 지난 뒤의 로그입니다. 전체 54줄 가운데 19:20 이후만 뽑았습니다.

```text
labadmin@agent-server:~$ date '+%F %T'; sudo wc /var/log/agent-app/monitor.log
2026-12-23 19:38:13
  54  324 3430 /var/log/agent-app/monitor.log
labadmin@agent-server:~$ sudo awk '$2 >= "19:20"' /var/log/agent-app/monitor.log
[2026-12-23 19:20:01] PID:3218 CPU:7.2% MEM:8.7% DISK_USED:28%
[2026-12-23 19:21:01] PID:3218 CPU:4.5% MEM:8.5% DISK_USED:29%
[2026-12-23 19:22:01] PID:3218 CPU:6.4% MEM:10.9% DISK_USED:29%
[2026-12-23 19:23:01] PID:3218 CPU:6.2% MEM:10.2% DISK_USED:29%
[2026-12-23 19:24:01] PID:3218 CPU:30.3% MEM:11.1% DISK_USED:29%
[2026-12-23 19:25:01] PID:3218 CPU:3.0% MEM:9.8% DISK_USED:29%
[2026-12-23 19:26:01] PID:3218 CPU:2.5% MEM:9.4% DISK_USED:29%
[2026-12-23 19:27:01] PID:3218 CPU:29.9% MEM:10.3% DISK_USED:29%
[2026-12-23 19:31:01] PID:4834 CPU:29.7% MEM:9.7% DISK_USED:28%
[2026-12-23 19:32:01] PID:4834 CPU:28.8% MEM:8.0% DISK_USED:28%
[2026-12-23 19:33:01] PID:4834 CPU:3.3% MEM:8.4% DISK_USED:28%
[2026-12-23 19:35:01] PID:4834 CPU:3.5% MEM:8.2% DISK_USED:28%
[2026-12-23 19:35:07] PID:4834 CPU:4.5% MEM:7.9% DISK_USED:28%
[2026-12-23 19:36:01] PID:4834 CPU:4.2% MEM:8.4% DISK_USED:28%
[2026-12-23 19:37:01] PID:4834 CPU:3.5% MEM:7.4% DISK_USED:28%
[2026-12-23 19:38:01] PID:4834 CPU:28.1% MEM:9.4% DISK_USED:28%
labadmin@agent-server:~$ sudo grep -vcE '^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\] PID:[0-9]+ CPU:[0-9.]+% MEM:[0-9.]+% DISK_USED:[0-9]+%$' /var/log/agent-app/monitor.log
0
labadmin@agent-server:~$ sudo grep -c WARNING /var/log/agent-app/monitor.log
0
```

- **누적**: 매분 한 줄씩 늘었습니다. `19:35:07`만 사람이 실행한 줄입니다.
- **형식**: 지정한 형식과 다른 줄은 0개, `WARNING`이 섞인 줄도 0개입니다.
- **빈 분**: 19:28~19:30은 프로그램을 멈춰 둔 때이고([16번](#16-아무도-보지-않는-사이-멈춘-경우)), 19:34는 권한 시험 때문에 스크립트가 시작하지 못한 때입니다([13번](#13-권한-조건-시험)).

경고는 별도 파일에 같은 시각으로 쌓였습니다.

```text
labadmin@agent-server:~$ sudo tail -8 /var/log/agent-app/monitor-warn.log
[2026-12-23 19:27:01] [WARNING] CPU threshold exceeded (29.9% > 20%)
[2026-12-23 19:27:01] [WARNING] MEM threshold exceeded (10.3% > 10%)
[2026-12-23 19:28:01] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
[2026-12-23 19:29:01] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
[2026-12-23 19:30:01] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
[2026-12-23 19:31:01] [WARNING] CPU threshold exceeded (29.7% > 20%)
[2026-12-23 19:32:01] [WARNING] CPU threshold exceeded (28.8% > 20%)
[2026-12-23 19:38:01] [WARNING] CPU threshold exceeded (28.1% > 20%)
labadmin@agent-server:~$ sudo grep -c 'CMD (/home/agent-admin/agent-app/bin/monitor.sh' /var/log/syslog
35
labadmin@agent-server:~$ sudo grep -cE ':0[0-3]\] PID' /var/log/agent-app/monitor.log
29
labadmin@agent-server:~$ sudo grep -cE ':0[0-3]\] \[ERROR\]' /var/log/agent-app/monitor-warn.log
5
```

마지막 세 숫자로 cron의 실행과 기록이 맞는지 대조했습니다. syslog에 남은 cron 실행 35번은 로그 줄 29개, `[ERROR]` 줄 5개, 시작하지 못한 19:34의 1번을 더한 수와 같습니다. 빠진 실행이 없습니다.

**시각이 어긋난 두 줄**: 로그에는 `10:18`로 찍힌 줄이 두 개 있습니다. 19:17과 19:18 사이에 호스트의 시계가 9시간 뒤로 갔다가 약 1분 뒤 돌아왔고, 그 사이에 실행된 두 번이 그 시각으로 기록됐습니다. 같은 호스트의 다른 시험용 컨테이너(호스트 시계를 바꿀 수 있는 특권 모드)에서 실행한 시간대 변경 명령이 호스트 시계까지 바꾼 것이 원인이었습니다. 로그는 고치지 않고 그대로 두었습니다. 로그의 시각은 서버 시계를 그대로 믿는다는 점을 보여 줍니다. 그래서 실제 서버는 NTP(시각을 맞춰 주는 서비스)로 시계를 맞춥니다.

```text
labadmin@agent-server:~$ sudo grep '10:18' /var/log/agent-app/monitor.log
[2026-12-23 10:18:01] PID:2434 CPU:7.4% MEM:9.1% DISK_USED:28%
[2026-12-23 10:18:22] PID:2434 CPU:6.0% MEM:8.9% DISK_USED:28%
```

## 9. cron 등록과 자동 실행

agent-admin의 crontab(계정별 예약 목록)에 매분 실행을 등록하고, 90초 뒤 줄 수를 다시 셌습니다.

```text
labadmin@agent-server:~$ echo '* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log' | sudo -u agent-admin crontab -
labadmin@agent-server:~$ sudo -u agent-admin crontab -l
* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log
labadmin@agent-server:~$ date '+%F %T'; sudo wc -l /var/log/agent-app/monitor.log
2026-12-23 19:03:48
1 /var/log/agent-app/monitor.log
labadmin@agent-server:~$ sleep 90
labadmin@agent-server:~$ date '+%F %T'; sudo wc -l /var/log/agent-app/monitor.log
2026-12-23 19:05:18
3 /var/log/agent-app/monitor.log
labadmin@agent-server:~$ sudo cat /var/log/agent-app/monitor.log
[2026-12-23 19:03:45] PID:742 CPU:8.7% MEM:14.8% DISK_USED:28%
[2026-12-23 19:04:01] PID:742 CPU:9.2% MEM:7.8% DISK_USED:28%
[2026-12-23 19:05:01] PID:742 CPU:5.0% MEM:6.6% DISK_USED:28%
labadmin@agent-server:~$ sudo grep CRON /var/log/syslog
Dec 23 19:03:39 agent-server cron[735]: (CRON) INFO (pidfile fd = 3)
Dec 23 19:03:39 agent-server cron[736]: (CRON) STARTUP (fork ok)
Dec 23 19:03:39 agent-server cron[736]: (CRON) INFO (Running @reboot jobs)
Dec 23 19:04:01 agent-server CRON[853]: (agent-admin) CMD (/home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log)
Dec 23 19:05:01 agent-server CRON[883]: (agent-admin) CMD (/home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log)
labadmin@agent-server:~$ sudo ls -l /var/log/agent-app/cron-error.log
-rw-rw-r-- 1 agent-admin agent-core 0 Dec 23 19:05 /var/log/agent-app/cron-error.log
```

- **로그 증가**: 1줄에서 3줄이 되었습니다.
- **수동과 자동의 구분**: `/var/log/syslog`의 CRON 줄은 `19:04:01`과 `19:05:01`입니다. 로그의 뒤 두 줄과 시각이 같습니다. 첫 줄 `19:03:45`는 syslog에 없으므로 1번에서 손으로 실행한 결과입니다.
- `systemd`가 없는 컨테이너라 `journalctl -u cron` 대신 `/var/log/syslog`로 확인했습니다.

등록한 줄은 다음과 같이 읽습니다.

| 부분 | 뜻 |
|---|---|
| `* * * * *` | 분, 시, 일, 월, 요일. 모두 `*`라서 매분 |
| `/home/agent-admin/agent-app/bin/monitor.sh` | 실행할 명령. 절대 경로(`/`부터 적은 전체 경로)로 적음 |
| `> /dev/null` | 콘솔 출력은 버림. 경고는 스크립트가 이미 `monitor-warn.log`에 남김 |
| `2> /var/log/agent-app/cron-error.log` | 예상 못 한 오류는 이 파일에. `>>`가 아니라 `>`라서 마지막 실행의 오류만 남고 파일이 커지지 않음 |

## 10. cron 환경의 차이

cron이 넘겨주는 환경을 보려고 시험용 줄 세 개를 1분 동안만 더 등록했습니다.

```text
labadmin@agent-server:~$ printf '%s\n' '* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log' \
>   '* * * * * env | sort > /tmp/cron-env.txt; pwd >> /tmp/cron-env.txt' \
>   '* * * * * command -v ufw > /tmp/cron-ufw.txt || echo "ufw not found in $PATH" >> /tmp/cron-ufw.txt' \
>   '* * * * * monitor.sh > /tmp/cron-relative.txt 2>&1' | sudo -u agent-admin crontab -
labadmin@agent-server:~$ sudo -u agent-admin crontab -l
* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log
* * * * * env | sort > /tmp/cron-env.txt; pwd >> /tmp/cron-env.txt
* * * * * command -v ufw > /tmp/cron-ufw.txt || echo "ufw not found in $PATH" >> /tmp/cron-ufw.txt
* * * * * monitor.sh > /tmp/cron-relative.txt 2>&1
labadmin@agent-server:~$ sleep 60
labadmin@agent-server:~$ cat /tmp/cron-env.txt
HOME=/home/agent-admin
LOGNAME=agent-admin
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games:/usr/local/games:/snap/bin
PWD=/home/agent-admin
SHELL=/bin/sh
/home/agent-admin
labadmin@agent-server:~$ sudo -iu agent-admin env | sort | grep -v '^SUDO_'
AGENT_HOME=/home/agent-admin/agent-app
AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys
AGENT_PORT=15034
AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files
HOME=/home/agent-admin
HOSTNAME=agent-server
LOGNAME=agent-admin
LS_COLORS=
MAIL=/var/mail/agent-admin
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin
PWD=/home/agent-admin
SHELL=/bin/bash
SHLVL=0
TERM=dumb
USER=agent-admin
_=/usr/bin/env
labadmin@agent-server:~$ sudo -iu agent-admin sh -c 'command -v ufw'; cat /tmp/cron-ufw.txt
/usr/sbin/ufw
/usr/sbin/ufw
labadmin@agent-server:~$ cat /tmp/cron-relative.txt
/bin/sh: 1: monitor.sh: not found
```

- cron에는 `AGENT_HOME`을 비롯한 환경 변수 4종이 없습니다. `/etc/profile.d/agent-env.sh`는 로그인 셸만 읽기 때문입니다. 셸도 `/bin/bash`가 아니라 `/bin/sh`입니다.
- 경로 없이 적은 `monitor.sh`는 `not found`로 실패했습니다. 스크립트가 있는 `bin`은 PATH에 없습니다. 그래서 crontab에는 절대 경로를 적습니다.
- 미션 안내에는 cron의 PATH에 `/usr/sbin`이 없다고 되어 있는데 이 서버에는 있었습니다. Ubuntu 22.04의 cron은 `-P` 옵션으로 뜨고([0번](#0-실습-서버-준비)의 `/usr/sbin/cron -P`), 이 옵션은 PATH를 새로 정하지 말고 물려받으라는 뜻입니다. `-P`가 없는 cron은 `/usr/bin:/bin`만 씁니다. 어느 쪽이든 같게 돌도록 스크립트 안에서 PATH를 정했습니다(`bin/monitor.sh` 15행).

시험 줄을 지우고, 환경 변수를 모두 비운 채(`env -i`) 실행해도 정상으로 끝나는지 확인했습니다.

```text
labadmin@agent-server:~$ echo '* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log' | sudo -u agent-admin crontab -
labadmin@agent-server:~$ sudo -u agent-admin crontab -l
* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log
labadmin@agent-server:~$ sudo -u agent-admin env -i /bin/sh -c /home/agent-admin/agent-app/bin/monitor.sh
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 2434)
Checking port 15034 ... [OK]
...
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
```

## 11. 로그 용량 관리

설정과 동작은 모두 `bin/monitor.sh` 안에 있습니다. 파일 하나의 최대 크기 10MB(29행), 원본을 포함해 남길 파일 수 10개(30행)입니다.

```bash
LOG_MAX_BYTES=$((10 * 1024 * 1024))         # 요구사항 7: 파일 하나의 최대 크기 10MB
LOG_KEEP=10                                 # 요구사항 7: 원본을 포함해 남길 파일 수
LINE_ROOM=200                               # 다음 한 줄이 들어갈 여유(바이트). 가장 긴 줄보다 넉넉하다
```

로그 한 줄을 쓰기 직전마다 `rotate_log`가 크기를 봅니다. 한 줄을 더하면 10MB를 넘을 것 같으면 `.8`을 `.9`로, `.7`을 `.8`로 차례로 밀고, 쓰던 파일을 `.1`로 바꾼 뒤 새 파일에 씁니다. `.9`가 이미 있으면 덮어써져 사라지므로 원본과 `.1`~`.9`, 모두 10개를 넘지 않습니다. 경고 파일에도 같은 규칙을 씁니다.

실습 기간에는 10MB에 닿지 않으므로, 마지막 줄을 복사해 한도까지 채운 뒤 실행했습니다. 처음 한 번은 `monitor.log`가 `.1`로 넘어가고 새 파일이 64바이트로 시작했습니다. 이어서 11번을 더 채워도 파일은 10개에서 멈췄고, 어느 것도 10,485,760바이트를 넘지 않았습니다. 시험이 끝나고 미리 복사해 둔 원래 로그로 되돌렸습니다.

```text
labadmin@agent-server:~$ line="$(sudo tail -1 $L/monitor.log)"; n=$((10 * 1024 * 1024 / (${#line} + 1))); echo "$n"
166440
labadmin@agent-server:~$ fill() { yes "$line" | head -n "$n" | sudo -u agent-admin tee $L/monitor.log > /dev/null; }
labadmin@agent-server:~$ fill; sudo ls -l $L | grep monitor
-rw-rw---- 1 agent-admin agent-core     2103 Dec 23 19:19 monitor-warn.log
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log
labadmin@agent-server:~$ sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" | tail -1
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ sudo ls -l $L | grep monitor
-rw-rw---- 1 agent-admin agent-core     2172 Dec 23 19:21 monitor-warn.log
-rw-rw---- 1 agent-admin agent-core       64 Dec 23 19:21 monitor.log
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.1
labadmin@agent-server:~$ for i in $(seq 11); do fill; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" > /dev/null; done
labadmin@agent-server:~$ sudo ls -l $L | grep monitor
-rw-rw---- 1 agent-admin agent-core     2448 Dec 23 19:21 monitor-warn.log
-rw-rw---- 1 agent-admin agent-core       64 Dec 23 19:21 monitor.log
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.1
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.2
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.3
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.4
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.5
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.6
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.7
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.8
-rw-rw---- 1 agent-admin agent-core 10485720 Dec 23 19:21 monitor.log.9
labadmin@agent-server:~$ sudo ls $L | grep -cE '^monitor\.log(\.[0-9]+)?$'
10
labadmin@agent-server:~$ sudo sh -c "rm -f $L/monitor*; cp -a /home/labadmin/keep/monitor* $L/; rm -rf /home/labadmin/keep"; sudo ls -l $L | grep monitor
-rw-rw---- 1 agent-admin agent-core  2103 Dec 23 19:19 monitor-warn.log
-rw-rw---- 1 agent-admin agent-core  2539 Dec 23 19:21 monitor.log
```

많이 쓰는 도구인 logrotate와도 비교했습니다. 같은 권한의 시험 디렉터리에서 강제로 한 번 돌리니, 그룹이 쓸 수 있는 디렉터리라며 로그를 건너뛰었습니다. `su`로 실행 계정을 정해 주자 순환했습니다. 이 컨테이너의 기본 일정은 하루 한 번(`25 6 * * *`)입니다. systemd가 있는 서버는 타이머가 하루 한 번 돌립니다.

```text
labadmin@agent-server:~$ printf '%s\n' '/tmp/lr/monitor.log {' '    size 10M' '    rotate 9' '}' | sudo tee /tmp/lr.conf
/tmp/lr/monitor.log {
    size 10M
    rotate 9
}
labadmin@agent-server:~$ sudo logrotate -f /tmp/lr.conf
error: skipping "/tmp/lr/monitor.log" because parent directory has insecure permissions (It's world writable or writable by group which is not "root") Set "su" directive in config file to tell logrotate which user/group should be used for rotation.
labadmin@agent-server:~$ echo $?
1
labadmin@agent-server:~$ sudo sed -i 's/^    rotate 9/    rotate 9\n    su agent-admin agent-core/' /tmp/lr.conf; cat /tmp/lr.conf
/tmp/lr/monitor.log {
    size 10M
    rotate 9
    su agent-admin agent-core
}
labadmin@agent-server:~$ sudo logrotate -f /tmp/lr.conf; echo $?; sudo ls -l /tmp/lr
0
total 4
-rw-rw---- 1 agent-admin agent-core 2858 Dec 23 19:26 monitor.log.1
labadmin@agent-server:~$ grep daily /etc/crontab; ls /etc/cron.daily
25 6	* * *	root	test -x /usr/sbin/anacron || ( cd / && run-parts --report /etc/cron.daily )
apt-compat  dpkg  logrotate  man-db
```

매 실행마다 검사해 10MB를 넘기지 않는 점과 root 권한이 필요 없는 점 때문에 스크립트 안의 `rotate_log`를 골랐습니다. 두 방식의 자세한 비교는 [README](../README.md#로그-용량-관리-방식-스크립트-안의-rotate_log)에 있습니다.

## 12. 점검 명령을 고른 이유

### 프로세스: `pgrep -f`에 전체 경로를 고정

```text
labadmin@agent-server:~$ APP="$AGENT_HOME/agent-app-linux-x86"
labadmin@agent-server:~$ ps -o pid,comm,args -p "$(pgrep -d, -f "^$APP")"
    PID COMMAND         COMMAND
   2434 agent-app-linux /home/agent-admin/agent-app/agent-app-linux-x86
   2462 agent-app-linux /home/agent-admin/agent-app/agent-app-linux-x86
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
labadmin@agent-server:~$ sudo pkill -f "^$APP"; sleep 1
labadmin@agent-server:~$ bash -c 'sleep 5; : agent-app-linux-x86' &
[1] 3122
labadmin@agent-server:~$ pgrep -af agent-app-linux-x86 | cut -c 1-90
3122 bash -c sleep 5; : agent-app-linux-x86
labadmin@agent-server:~$ pgrep -af "^$APP"
labadmin@agent-server:~$ echo $?
1
labadmin@agent-server:~$ ps -ef | grep agent-app-linux-x86 | cut -c 1-110
labadmin    3122    3100  0 19:19 pts/0    00:00:00 bash -c sleep 5; : agent-app-linux-x86
labadmin    3128    3100  0 19:19 pts/0    00:00:00 grep --color=auto agent-app-linux-x86
```

| 방법 | 위 시험의 결과 | 판정 |
|---|---|---|
| `pgrep agent-app-linux-x86` | 프로그램이 돌고 있는데 0건, 종료 코드 1 | 커널이 프로세스 이름을 15자(`agent-app-linux`)까지만 보관해서 19자 이름과 맞지 않음 |
| `pgrep -f agent-app-linux-x86` | 프로그램이 꺼졌는데 1건 (`bash -c ...`) | 명령줄에 이름만 들어 있어도 잡음 |
| `ps -ef \| grep 이름` | 프로그램이 꺼졌는데 2건 (`grep` 자신 포함) | 거르는 명령이 목록에 함께 잡힘 |
| `pgrep -f "^전체 경로"` | 켜짐 2건, 꺼짐 0건 | 채택. 명령줄이 그 경로로 **시작하는** 프로세스만 셈 |

`bin/monitor.sh` 55행은 마지막 방법에 `./`로 띄우거나 경로 없이 띄운 경우까지 더해 셉니다. 하나 이상 나오면 정상으로 보고, 첫 번째 번호를 로그의 PID로 씁니다.

### 포트: `ss`

```text
labadmin@agent-server:~$ sleep 4; ss -ltn 'sport = :15034' | cat
[1]-  Done                    bash -c 'sleep 5; : agent-app-linux-x86'
State  Recv-Q Send-Q Local Address:Port  Peer Address:PortProcess
LISTEN 0      1            0.0.0.0:15034      0.0.0.0:*          
labadmin@agent-server:~$ for i in 1 2 3 4; do nc -z -w 2 127.0.0.1 15034; echo "nc $i: exit $?"; done
nc 1: exit 0
nc 2: exit 0
nc 3: exit 1
nc 4: exit 1
labadmin@agent-server:~$ ss -ltn 'sport = :15034' | cat
State  Recv-Q Send-Q Local Address:Port  Peer Address:PortProcess
LISTEN 2      1            0.0.0.0:15034      0.0.0.0:*          
labadmin@agent-server:~$ sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh" | grep port
Checking port 15034 ... [OK]
```

`ss`는 커널이 가진 소켓(통신 창구) 목록을 읽기만 하므로 프로그램을 건드리지 않습니다. `nc`는 실제로 접속합니다. 이 프로그램은 대기 자리가 1개(`Send-Q 1`)이고 들어온 연결을 꺼내 가지 않아서, 접속 시험 두 번에 자리가 찼고(`Recv-Q 2`) 세 번째부터 실패했습니다. 매분 `nc`로 점검했다면 점검이 장애를 만들었을 것입니다. 시험 뒤에는 프로그램을 다시 띄워 대기 자리를 비웠습니다.

## 13. 권한 조건 시험

소유자(agent-dev)와 실행 계정(agent-admin)이 다를 때 무엇이 필요한지, 권한을 하나씩 빼면서 확인했습니다.

```text
labadmin@agent-server:~$ M="$AGENT_HOME/bin/monitor.sh"
labadmin@agent-server:~$ sudo -u agent-dev "$M" | tail -1; echo ${PIPESTATUS[0]}
[INFO] Log appended: /var/log/agent-app/monitor.log
0
labadmin@agent-server:~$ sudo chmod 700 "$M"; ls -l "$M"; sudo -u agent-admin "$M"
-rwx------ 1 agent-dev agent-core 10003 Dec 23 19:03 /home/agent-admin/agent-app/bin/monitor.sh
sudo: unable to execute /home/agent-admin/agent-app/bin/monitor.sh: Permission denied
labadmin@agent-server:~$ echo $?
1
labadmin@agent-server:~$ sudo chmod 710 "$M"; ls -l "$M"; sudo -u agent-admin "$M"
-rwx--x--- 1 agent-dev agent-core 10003 Dec 23 19:03 /home/agent-admin/agent-app/bin/monitor.sh
/bin/bash: /home/agent-admin/agent-app/bin/monitor.sh: Permission denied
labadmin@agent-server:~$ echo $?
126
labadmin@agent-server:~$ sudo chmod 750 "$M"; ls -l "$M"
-rwxr-x--- 1 agent-dev agent-core 10003 Dec 23 19:03 /home/agent-admin/agent-app/bin/monitor.sh
labadmin@agent-server:~$ sudo chown root /var/log/agent-app/monitor.log; sudo chmod 640 /var/log/agent-app/monitor.log; sudo ls -l /var/log/agent-app/monitor.log
-rw-r----- 1 root agent-core 1906 Dec 23 19:16 /var/log/agent-app/monitor.log
labadmin@agent-server:~$ sudo -u agent-admin "$M" | tail -1; echo ${PIPESTATUS[0]}
/home/agent-admin/agent-app/bin/monitor.sh: line 188: /var/log/agent-app/monitor.log: Permission denied
[ERROR] cannot write /var/log/agent-app/monitor.log
[WARNING] CPU threshold exceeded (34.2% > 20%)
1
labadmin@agent-server:~$ sudo chmod 660 /var/log/agent-app/monitor.log; sudo -u agent-admin "$M" | tail -1; echo ${PIPESTATUS[0]}
[INFO] Log appended: /var/log/agent-app/monitor.log
0
labadmin@agent-server:~$ sudo chown agent-admin /var/log/agent-app/monitor.log; sudo ls -l /var/log/agent-app/monitor.log
-rw-rw---- 1 agent-admin agent-core 1970 Dec 23 19:16 /var/log/agent-app/monitor.log
```

| 바꾼 것 | 결과 | 알 수 있는 것 |
|---|---|---|
| `750` (원래) | 실행됨 | 그룹의 `r-x`로 충분함 |
| `700` | `Permission denied`, 1 | 그룹 권한이 없으면 실행 계정이 시작도 못 함 |
| `710` | `/bin/bash: ... Permission denied`, 126 | 스크립트는 bash가 **읽어서** 실행하므로 `x`만으로는 부족하고 `r`도 필요함 |
| 로그 파일이 `root` 소유 `640` | `cannot write`, 1 | 스크립트를 실행할 수 있어도 결과를 쓸 권한은 따로 필요함 |
| 로그 파일이 `660` | 실행됨 | 주인이 달라도 그룹에 `w`가 있으면 씀 |

디렉터리의 `x`도 빼 보았습니다. 파일 권한은 그대로 `750`인데 `bin`에 그룹의 `x`가 없으니 파일에 닿지 못했습니다.

```text
labadmin@agent-server:~$ sudo chmod 741 "$AGENT_HOME/bin"; ls -ld "$AGENT_HOME/bin"
drwxr----x 2 agent-dev agent-core 4096 Dec 23 19:25 /home/agent-admin/agent-app/bin
labadmin@agent-server:~$ sudo -u agent-admin sh -c "$AGENT_HOME/bin/monitor.sh"
sh: 1: /home/agent-admin/agent-app/bin/monitor.sh: Permission denied
labadmin@agent-server:~$ echo $?
126
labadmin@agent-server:~$ sudo chmod 751 "$AGENT_HOME/bin"; ls -ld "$AGENT_HOME/bin"
drwxr-x--x 2 agent-dev agent-core 4096 Dec 23 19:25 /home/agent-admin/agent-app/bin
labadmin@agent-server:~$ sudo -u agent-admin sh -c "$AGENT_HOME/bin/monitor.sh" | tail -1
[INFO] Log appended: /var/log/agent-app/monitor.log
```

이 시험을 하던 중 `19:34:01`의 cron 실행이 겹쳐 실패했습니다. 스크립트가 시작조차 못 했으므로 `monitor.log`에도 `monitor-warn.log`에도 아무 줄이 없었고, 이유는 crontab 줄의 `2>`가 받아 둔 `cron-error.log`에만 있었습니다.

```text
/bin/sh: 1: /home/agent-admin/agent-app/bin/monitor.sh: Permission denied
```

위 표의 네 번째 시험이 `umask 007`(`bin/monitor.sh` 20행)을 둔 이유입니다. `umask`는 새 파일에서 뺄 권한입니다. 처음에는 `027`이라 로그가 `640`으로 생겼고, 누군가 `sudo`로 한 번 먼저 실행하면 파일 주인이 root가 되어 그 뒤 cron이 계속 실패하는 문제가 있었습니다. `007`로 바꾸면 `660`이 되어 agent-core 그룹 누구든 이어서 쓸 수 있습니다.

소유자를 나눈 효과도 확인했습니다. 실행 계정 agent-admin은 스크립트를 고치거나 지울 수 없습니다. 다만 상위 디렉터리 `$AGENT_HOME`의 주인이라 `bin` 디렉터리의 이름은 바꿀 수 있었습니다. 바로 되돌렸습니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin sh -c 'echo "# test" >> /home/agent-admin/agent-app/bin/monitor.sh'
sh: 1: cannot create /home/agent-admin/agent-app/bin/monitor.sh: Permission denied
labadmin@agent-server:~$ sudo -u agent-admin rm -f /home/agent-admin/agent-app/bin/monitor.sh
rm: cannot remove '/home/agent-admin/agent-app/bin/monitor.sh': Permission denied
labadmin@agent-server:~$ ls -ld "$AGENT_HOME" "$AGENT_HOME/bin"
drwxr-x--x 5 agent-admin agent-core 4096 Dec 23 19:20 /home/agent-admin/agent-app
drwxr-x--x 2 agent-dev   agent-core 4096 Dec 23 19:22 /home/agent-admin/agent-app/bin
labadmin@agent-server:~$ sudo -u agent-admin mv "$AGENT_HOME/bin" "$AGENT_HOME/bin.x"; echo $?; sudo ls "$AGENT_HOME"
0
agent-app-linux-arm64  agent-app-linux-x86  api_keys  bin.x  upload_files
labadmin@agent-server:~$ sudo -u agent-admin mv "$AGENT_HOME/bin.x" "$AGENT_HOME/bin"; ls -l "$AGENT_HOME/bin/monitor.sh"
-rwxr-x--- 1 agent-dev agent-core 10003 Dec 23 19:03 /home/agent-admin/agent-app/bin/monitor.sh
```

## 14. 보너스 1 요약 리포트

`bin/report.sh`를 관제 스크립트와 같은 방법으로 배치하고 [8번](#8-로그-포맷과-누적)의 로그를 그대로 읽었습니다. 시작 시각만 주면 그때부터 끝까지 봅니다.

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

- `Samples`는 표본 수, 즉 그 구간에서 측정한 횟수입니다. 16줄이 모두 계산에 들어갔습니다.
- `Minutes`는 기록이 있는 분의 수입니다. 19분 가운데 4분이 비었고, 8번에서 본 19:28, 19:29, 19:30, 19:34와 같습니다.
- `MAX AT`은 최댓값이 나온 시각입니다. 그 시각의 `monitor-warn.log`와 프로그램 로그를 찾아보는 출발점이 됩니다.

인자 없이 실행하면 전체를 봅니다. 부하 시험의 최댓값 99.8%, 18.4%, 86%가 그대로 나옵니다. 빈 분이 529로 큰 것은 8번에서 설명한 `10:18` 두 줄이 시작 시각을 앞당겼기 때문입니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin "$AGENT_HOME/bin/report.sh"
====== MONITOR REPORT ======
Period  : 2026-12-23 10:18:01 ~ 2026-12-23 19:38:01
Samples : 54 (skipped lines: 0)
Minutes : 32 of 561 recorded, 529 missing

ITEM   AVG(%)   MAX(%)   MIN(%)  SAMPLES   MAX AT
CPU       16.2     99.8      2.5       54   2026-12-23 19:09:23
MEM        8.7     18.4      4.7       54   2026-12-23 19:10:17
DISK      29.2     86.0     28.0       54   2026-12-23 19:10:41
```

두 줄뿐인 구간으로 계산을 확인했습니다. CPU 평균은 `(9.2 + 5.0) / 2 = 7.1`, 메모리 평균은 `(7.8 + 6.6) / 2 = 7.2`입니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin "$AGENT_HOME/bin/report.sh" "2026-12-23 19:04" "2026-12-23 19:06"
====== MONITOR REPORT ======
Period  : 2026-12-23 19:04:01 ~ 2026-12-23 19:05:01
Samples : 2 (skipped lines: 0)
Minutes : 2 of 2 recorded, 0 missing

ITEM   AVG(%)   MAX(%)   MIN(%)  SAMPLES   MAX AT
CPU        7.1      9.2      5.0        2   2026-12-23 19:04:01
MEM        7.2      7.8      6.6        2   2026-12-23 19:04:01
DISK      28.0     28.0     28.0        2   2026-12-23 19:04:01
...
[2026-12-23 19:04:01] PID:742 CPU:9.2% MEM:7.8% DISK_USED:28%
[2026-12-23 19:05:01] PID:742 CPU:5.0% MEM:6.6% DISK_USED:28%
```

시각을 잘못 적었거나, 구간에 기록이 없거나, 로그를 읽을 수 없는 계정이면 이유를 알리고 0이 아닌 코드로 끝납니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin "$AGENT_HOME/bin/report.sh" "어제쯤"
[ERROR] invalid time: 어제쯤
labadmin@agent-server:~$ echo $?
2
labadmin@agent-server:~$ sudo -u agent-admin "$AGENT_HOME/bin/report.sh" "2026-12-01 00:00" "2026-12-02 00:00"
[ERROR] no samples in range (2026-12-01 00:00:00 ~ 2026-12-02 00:00:00)
labadmin@agent-server:~$ echo $?
1
labadmin@agent-server:~$ bash ~/lab/report.sh
[ERROR] no log to read: /var/log/agent-app/monitor.log (account: labadmin)
labadmin@agent-server:~$ echo $?
1
```

## 15. 보너스 2 보존 정책

`bin/archive.sh`를 관제 스크립트와 같은 방법으로 배치하고 실행했습니다. 첫 실행은 없던 보관소를 만들었고, 두 번 모두 대상이 0개라 한 줄만 남기고 정상 종료했습니다.

```text
labadmin@agent-server:~$ sudo install -o agent-dev -g agent-core -m 750 ~/lab/archive.sh "$AGENT_HOME/bin/archive.sh"; A="$AGENT_HOME/bin/archive.sh"; ls -l "$A"
-rwxr-x--- 1 agent-dev agent-core 4593 Dec 23 19:25 /home/agent-admin/agent-app/bin/archive.sh
labadmin@agent-server:~$ sudo ls $L
agent_app.log  cron-error.log  monitor-warn.log  monitor.log
labadmin@agent-server:~$ sudo -u agent-admin "$A"; echo $?
[2026-12-23 19:25:06] [INFO] created /var/log/agent-app/archive
[2026-12-23 19:25:06] [INFO] done: archived=0 deleted=0 failed=0
0
labadmin@agent-server:~$ sudo -u agent-admin "$A"; echo $?
[2026-12-23 19:25:06] [INFO] done: archived=0 deleted=0 failed=0
0
labadmin@agent-server:~$ sudo ls -ld $L/archive
drwxrws--- 2 agent-admin agent-core 4096 Dec 23 19:25 /var/log/agent-app/archive
```

대상을 만들려고 파일의 수정 시각을 과거로 바꿨습니다. `monitor.log.1`은 6일 전, `monitor.log.2`와 `monitor-warn.log.1`은 8일 전, 압축 파일 두 개는 29일 전과 31일 전입니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin cp $L/monitor.log $L/monitor.log.1; sudo -u agent-admin touch -d '6 days ago' $L/monitor.log.1
labadmin@agent-server:~$ sudo -u agent-admin cp $L/monitor.log $L/monitor.log.2; sudo -u agent-admin touch -d '8 days ago' $L/monitor.log.2
labadmin@agent-server:~$ sudo -u agent-admin cp $L/monitor-warn.log $L/monitor-warn.log.1; sudo -u agent-admin touch -d '8 days ago' $L/monitor-warn.log.1
labadmin@agent-server:~$ for d in 29 31; do sudo gzip -c $L/monitor.log | sudo -u agent-admin tee $L/archive/monitor-$d-days.log.gz > /dev/null; sudo -u agent-admin touch -d "$d days ago" $L/archive/monitor-$d-days.log.gz; done
labadmin@agent-server:~$ date '+%F %T'; sudo ls -l --time-style='+%F %T' $L $L/archive
2026-12-23 19:25:08
/var/log/agent-app:
total 84
-rw-rw-r-- 1 agent-admin agent-core 55466 2026-12-23 19:25:03 agent_app.log
drwxrws--- 2 agent-admin agent-core  4096 2026-12-23 19:25:07 archive
-rw-rw-r-- 1 agent-admin agent-core     0 2026-12-23 19:25:01 cron-error.log
-rw-rw---- 1 agent-admin agent-core  2379 2026-12-23 19:24:02 monitor-warn.log
-rw-rw---- 1 agent-admin agent-core  2379 2026-12-15 19:25:07 monitor-warn.log.1
-rw-rw---- 1 agent-admin agent-core  2795 2026-12-23 19:25:02 monitor.log
-rw-rw---- 1 agent-admin agent-core  2795 2026-12-17 19:25:07 monitor.log.1
-rw-rw---- 1 agent-admin agent-core  2795 2026-12-15 19:25:07 monitor.log.2

/var/log/agent-app/archive:
total 8
-rw-rw-r-- 1 agent-admin agent-core 510 2026-11-24 19:25:07 monitor-29-days.log.gz
-rw-rw-r-- 1 agent-admin agent-core 510 2026-11-22 19:25:07 monitor-31-days.log.gz
labadmin@agent-server:~$ sudo -u agent-admin "$A"; echo $?
[2026-12-23 19:25:08] [INFO] archived monitor.log.2 -> monitor-20261215-192507.log.gz
[2026-12-23 19:25:08] [INFO] archived monitor-warn.log.1 -> monitor-warn-20261215-192507.log.gz
[2026-12-23 19:25:08] [INFO] deleted monitor-31-days.log.gz
[2026-12-23 19:25:08] [INFO] done: archived=2 deleted=1 failed=0
0
...

/var/log/agent-app/archive:
total 12
-rw-rw---- 1 agent-admin agent-core 512 2026-12-15 19:25:07 monitor-20261215-192507.log.gz
-rw-rw-r-- 1 agent-admin agent-core 510 2026-11-24 19:25:07 monitor-29-days.log.gz
-rw-rw---- 1 agent-admin agent-core 457 2026-12-15 19:25:07 monitor-warn-20261215-192507.log.gz
labadmin@agent-server:~$ sudo -u agent-admin sh -c "zcat $L/archive/monitor-2026*.gz | head -2"
[2026-12-23 19:03:45] PID:742 CPU:8.7% MEM:14.8% DISK_USED:28%
[2026-12-23 19:04:01] PID:742 CPU:9.2% MEM:7.8% DISK_USED:28%
```

- 8일 된 두 개만 압축되어 보관소로 갔고, 6일 된 `monitor.log.1`은 남았습니다.
- 31일 된 압축 파일만 지워졌고, 29일 된 것은 남았습니다.
- 압축 파일의 이름과 수정 시각은 원본의 마지막 기록 시각입니다. 그래서 30일도 "압축한 날"이 아니라 "마지막 기록"부터 셉니다. 풀어 보면 내용이 그대로입니다.
- `find -mtime +7`은 날수를 내림해서 꽉 찬 8일이 지나야 잡습니다. `! -newermt '7 days ago'`를 써서 정확히 7일을 기준으로 삼았습니다.

쓰고 있는 `monitor.log`도 첫 줄이 7일보다 오래되면 번호 파일로 넘깁니다. 첫 줄의 날짜를 9일 전으로 바꿔 확인했습니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin sed -i '1s/2026-12-23/2026-12-14/' $L/monitor.log; sudo head -2 $L/monitor.log
[2026-12-14 19:03:45] PID:742 CPU:8.7% MEM:14.8% DISK_USED:28%
[2026-12-23 19:04:01] PID:742 CPU:9.2% MEM:7.8% DISK_USED:28%
labadmin@agent-server:~$ sudo -u agent-admin "$A"; echo $?
[2026-12-23 19:25:09] [INFO] cut /var/log/agent-app/monitor.log (first line: 2026-12-14 19:03:45)
[2026-12-23 19:25:09] [INFO] done: archived=0 deleted=0 failed=0
0
labadmin@agent-server:~$ sudo ls $L
agent_app.log  archive	cron-error.log	monitor-warn.log  monitor.log.1  monitor.log.2
```

권한이 모자라거나 디렉터리가 없는 경우입니다. 이유를 남기고 1로 끝나며, 파일은 건드리지 않습니다.

```text
labadmin@agent-server:~$ sudo chmod 550 $L/archive; sudo -u agent-admin "$A"; echo $?
[2026-12-23 19:25:09] [ERROR] no permission on /var/log/agent-app/archive (account: agent-admin)
1
labadmin@agent-server:~$ sudo chmod 2770 $L/archive; sudo -u agent-test "$A"; echo $?
sudo: unable to execute /home/agent-admin/agent-app/bin/archive.sh: Permission denied
1
labadmin@agent-server:~$ sudo mv $L $L.off; sudo -u agent-admin "$A"; echo $?
[2026-12-23 19:25:10] [ERROR] log directory not found: /var/log/agent-app
1
```

압축이 도중에 실패하는 경우도 만들어 보았습니다. `ulimit -f 0`은 파일을 한 바이트도 쓰지 못하게 막는 설정입니다. 원본은 그대로 남았고, 쓰다 만 압축 파일은 지워졌습니다.

```text
labadmin@agent-server:~$ sudo -u agent-admin bash -c "ulimit -f 0; $AGENT_HOME/bin/archive.sh"; echo $?
/home/agent-admin/agent-app/bin/archive.sh: line 55:   395 File size limit exceededgzip -c "$file" > "$target.tmp"
[2026-12-23 19:42:09] [ERROR] cannot archive /var/log/agent-app/monitor.log.3
[2026-12-23 19:42:09] [INFO] done: archived=0 deleted=0 failed=1
1
labadmin@agent-server:~$ sudo ls $L $L/archive; sudo cmp $L/monitor.log.3 $L/monitor.log && echo "원본 그대로"
/var/log/agent-app:
agent_app.log  archive	archive-cron.log  cron-error.log  monitor-warn.log  monitor.log  monitor.log.3

/var/log/agent-app/archive:
원본 그대로
```

마지막으로 cron에서도 도는지 1분 동안만 매분으로 등록해 보고, 매일 0시 10분으로 바꿨습니다.

```text
labadmin@agent-server:~$ (sudo -u agent-admin crontab -l; echo '* * * * * /home/agent-admin/agent-app/bin/archive.sh >> /var/log/agent-app/archive-cron.log 2>&1') | sudo -u agent-admin crontab -
labadmin@agent-server:~$ sleep 60; sudo grep 'archive.sh' /var/log/syslog; sudo cat /var/log/agent-app/archive-cron.log
...
Dec 23 19:26:01 agent-server CRON[4614]: (agent-admin) CMD (/home/agent-admin/agent-app/bin/archive.sh >> /var/log/agent-app/archive-cron.log 2>&1)
[2026-12-23 19:26:01] [INFO] created /var/log/agent-app/archive
[2026-12-23 19:26:01] [INFO] done: archived=0 deleted=0 failed=0
labadmin@agent-server:~$ printf '%s\n' '* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log' '10 0 * * * /home/agent-admin/agent-app/bin/archive.sh >> /var/log/agent-app/archive-cron.log 2>&1' | sudo -u agent-admin crontab -
labadmin@agent-server:~$ sudo -u agent-admin crontab -l
* * * * * /home/agent-admin/agent-app/bin/monitor.sh > /dev/null 2> /var/log/agent-app/cron-error.log
10 0 * * * /home/agent-admin/agent-app/bin/archive.sh >> /var/log/agent-app/archive-cron.log 2>&1
```

## 16. 아무도 보지 않는 사이 멈춘 경우

미션 소개의 상황(밤사이 서비스가 종료됨)을 재현했습니다. 프로그램을 멈추고 175초 동안 손대지 않은 채 cron에만 맡겼다가 다시 띄웠습니다.

```text
labadmin@agent-server:~$ date '+%F %T'; sudo pkill -f "^$AGENT_HOME/agent-app-linux-x86"
2026-12-23 19:27:21
labadmin@agent-server:~$ sleep 175; date '+%F %T'
2026-12-23 19:30:16
labadmin@agent-server:~$ sudo -u agent-admin env AGENT_HOME="$AGENT_HOME" AGENT_PORT="$AGENT_PORT" \
>   AGENT_UPLOAD_DIR="$AGENT_UPLOAD_DIR" AGENT_KEY_PATH="$AGENT_KEY_PATH" \
>   nohup "$AGENT_HOME/agent-app-linux-x86" > /tmp/agent-app.log 2>&1 &
[1] 4832
labadmin@agent-server:~$ sleep 50; date '+%F %T'; sudo tail -4 /var/log/agent-app/monitor.log
2026-12-23 19:31:06
[2026-12-23 19:25:01] PID:3218 CPU:3.0% MEM:9.8% DISK_USED:29%
[2026-12-23 19:26:01] PID:3218 CPU:2.5% MEM:9.4% DISK_USED:29%
[2026-12-23 19:27:01] PID:3218 CPU:29.9% MEM:10.3% DISK_USED:29%
[2026-12-23 19:31:01] PID:4834 CPU:29.7% MEM:9.7% DISK_USED:28%
labadmin@agent-server:~$ sudo grep ERROR /var/log/agent-app/monitor-warn.log | tail -3
[2026-12-23 19:28:01] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
[2026-12-23 19:29:01] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
[2026-12-23 19:30:01] [ERROR] health check failed: process 'agent-app-linux-x86' is not running
```

두 파일을 함께 보면 멈춘 시각이 좁혀집니다. `monitor.log`에는 `19:27:01` 다음이 `19:31:01`이고, 그 사이 세 번의 점검은 `monitor-warn.log`에 `[ERROR]`로 남았습니다. 서비스는 19:27:01과 19:28:01 사이에 멈췄고 19:30:01과 19:31:01 사이에 살아났습니다. PID가 3218에서 4834로 바뀐 것은 새로 띄웠다는 표시입니다. 실제로 멈춘 시각은 `19:27:21`이었습니다.

## 17. 서버를 다시 켠 뒤

컨테이너를 재시작한 직후의 상태입니다.

```text
labadmin@agent-server:~$ grep ENABLED /etc/ufw/ufw.conf; sudo ufw status
ENABLED=yes
Status: inactive
...
labadmin@agent-server:~$ sleep 4; sudo -u agent-admin "$AGENT_HOME/bin/monitor.sh"
====== SYSTEM MONITOR RESULT ======
[HEALTH CHECK]
Checking process 'agent-app-linux-x86' ... [OK] (PID: 38)
Checking port 15034 ... [OK]
[STATUS CHECK]
Checking firewall ... [WARN]
[WARNING] firewall inactive
[RESOURCE MONITORING]
CPU Usage  : 5.5%
MEM Usage  : 8.1%
DISK Used  : 28%
[INFO] Log appended: /var/log/agent-app/monitor.log
labadmin@agent-server:~$ echo $?
0
labadmin@agent-server:~$ sleep 65; date '+%F %T'; sudo tail -1 /var/log/agent-app/monitor.log
2026-12-23 19:39:30
[2026-12-23 19:38:24] PID:38 CPU:5.5% MEM:8.1% DISK_USED:28%
```

- **방화벽**: 설정 파일은 `ENABLED=yes`인데 실제 상태는 `inactive`입니다. 컨테이너를 다시 켜면서 커널에 올려 둔 규칙이 사라졌기 때문입니다. 설정 파일만 읽는 점검이었다면 `[OK]`라고 했을 상황에서, 실제 상태를 묻는 `check_firewall`은 경고를 냈습니다.
- **cron**: 이 컨테이너에는 부팅 때 서비스를 켜 주는 systemd가 없어 cron이 돌지 않습니다. 65초를 기다려도 로그가 늘지 않았습니다.

`setup.sh`를 다시 실행해 방화벽과 cron을 켰습니다. crontab은 파일로 저장되어 있어 다시 등록하지 않아도 다음 분부터 로그가 이어졌습니다.

```text
[6/7] 방화벽 (UFW)
Status: active
[6.5/7] cron 서비스
...
labadmin@agent-server:~/lab$ sleep 60; date '+%F %T'; pgrep -a cron; sudo ufw status | head -1; sudo tail -2 /var/log/agent-app/monitor.log
2026-12-23 19:40:31
256 /usr/sbin/cron -P
Status: active
[2026-12-23 19:38:24] PID:38 CPU:5.5% MEM:8.1% DISK_USED:28%
[2026-12-23 19:40:01] PID:38 CPU:26.5% MEM:7.6% DISK_USED:28%
```

## 18. 원상 복구 확인

| 바꾼 것 | 되돌린 방법 | 되돌린 뒤의 출력 |
|---|---|---|
| 애플리케이션 종료 | 미션이 준 재실행 명령 | [3번](#3-애플리케이션-종료-상태) `Agent READY`, 종료 코드 0 |
| 멈춰 세운 프로그램 | `pkill -CONT` | [4번](#4-포트만-닫힌-상태) `Checking port 15034 ... [OK]` |
| 방화벽 끔 | `sudo ufw --force enable` | [5번](#5-방화벽-비활성-상태) `Status: active` |
| CPU 부하 | `kill %1 %2 %3 %4` | [6번](#6-cpu-부하-상태) `CPU Usage  : 3.7%` |
| 메모리, 디스크 부하 | 프로그램 종료, 파일 삭제 | [7번](#7-메모리와-디스크-임계값) `28%` |
| 시험용 crontab 줄 | 원래 한 줄로 다시 등록 | [10번](#10-cron-환경의-차이) `crontab -l` 출력 |
| 스크립트와 로그 권한 | `chmod 750`, `chmod 660`, `chown agent-admin` | [13번](#13-권한-조건-시험) `-rwxr-x---`, `-rw-rw----` |
| 용량, 보존 시험용 파일 | 복사해 둔 로그로 교체 | [11번](#11-로그-용량-관리) 마지막 목록 |

제공된 애플리케이션은 수정하지 않았습니다. 받은 파일과 서버에서 돌고 있는 파일의 해시(내용이 같으면 같은 값이 나오는 지문)가 같습니다. 아래 두 줄은 관제 스크립트로, 서버에 배치한 것과 원본이 같다는 확인입니다.

```text
labadmin@agent-server:~$ sha256sum ~/lab/agent-app-linux-x86; sudo sha256sum "$AGENT_HOME/agent-app-linux-x86"
cdbae8c066e734916b7cd25dc9e651818acf63b2e6817125ede5e85a4de0ff5a  /home/labadmin/lab/agent-app-linux-x86
cdbae8c066e734916b7cd25dc9e651818acf63b2e6817125ede5e85a4de0ff5a  /home/agent-admin/agent-app/agent-app-linux-x86
labadmin@agent-server:~$ sudo sha256sum "$AGENT_HOME/bin/monitor.sh" ~/lab/monitor.sh
1fc9df528afdbff2b2714c58d6b8521709a6ca36fa37bfbf231bec6435afbe88  /home/agent-admin/agent-app/bin/monitor.sh
1fc9df528afdbff2b2714c58d6b8521709a6ca36fa37bfbf231bec6435afbe88  /home/labadmin/lab/monitor.sh
```

