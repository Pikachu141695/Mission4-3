#!/bin/bash
# monitor.sh - 서버가 자기 상태를 스스로 점검하고 기록하는 관제 스크립트
# 미션 「컴퓨터가 알아서 자기 상태를 점검하게 만들기」의 제공 뼈대를 채운 것이다.
#
# 순서:      프로세스 -> 포트 -> 방화벽 -> 자원(CPU, 메모리, 디스크) -> 임계값 비교 -> 로그 한 줄
# 실행 계정: agent-admin (수동 실행과 cron 모두). 파일은 agent-dev:agent-core 소유, 권한 750.
# 종료 코드: 0 = 점검을 끝까지 마쳤다 (경고가 있어도 0)
#            1 = 서비스가 멈췄거나, 점검 결과를 구하거나 남기지 못했다

# ---------------------------------------------------------------
# 1. 경로와 값
#    cron은 로그인 셸의 환경 변수를 물려주지 않으므로 필요한 값을 모두 여기서 정한다 (요구사항 6).
# ---------------------------------------------------------------
# cron의 PATH는 /usr/bin:/bin 뿐일 수 있다. ufw가 있는 /usr/sbin까지 직접 적는다.
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
# 명령 출력의 언어와 소수점 모양을 고정한다. 아래에서 출력 문구를 비교하고 숫자를 계산하기 때문이다.
export LC_ALL=C
# 새로 만드는 로그 파일의 권한을 660(주인과 agent-core 그룹이 읽고 쓰기)으로 고정한다.
# 그룹 쓰기가 빠지면, 다른 계정이 먼저 만든 로그 파일에 agent-admin의 cron이 쓰지 못해 기록이 끊긴다.
umask 007

AGENT_HOME="/home/agent-admin/agent-app"    # 관제 대상 프로그램이 놓인 자리
LOG_FILE="/var/log/agent-app/monitor.log"   # 요구사항 5가 정한 로그 파일
WARN_FILE="/var/log/agent-app/monitor-warn.log"  # 요구사항 4가 정한 경고 전용 파일
PORT="15034"                                # 요구사항 2가 정한 관제 대상 포트
CPU_LIMIT="20"                              # 요구사항 4가 정한 임계값 셋 (%)
MEM_LIMIT="10"
DISK_LIMIT="80"
LOG_MAX_BYTES=$((10 * 1024 * 1024))         # 요구사항 7: 파일 하나의 최대 크기 10MB
LOG_KEEP=10                                 # 요구사항 7: 원본을 포함해 남길 파일 수
LINE_ROOM=200                               # 다음 한 줄이 들어갈 여유(바이트). 가장 긴 줄보다 넉넉하다

# 서버 종류에 맞는 실행 파일 이름. setup.sh와 같은 기준(uname -m)으로 고른다.
case "$(uname -m)" in
    aarch64|arm64) APP_NAME="agent-app-linux-arm64" ;;
    *)             APP_NAME="agent-app-linux-x86" ;;
esac

# 한 번의 실행이 남기는 모든 줄은 같은 시각을 쓴다. 그래야 두 로그 파일을 시각으로 맞춰 볼 수 있다.
NOW="$(date '+%Y-%m-%d %H:%M:%S')"

# 점검과 수집 결과를 담는 변수. 함수 안에서 값을 넣고 아래 분기와 로그 줄이 읽는다.
PID=""
CPU=""
MEM=""
DISK=""

# ---------------------------------------------------------------
# 2. 함수 틀
#    함수는 정상이면 return 0, 비정상이면 return 1로 끝낸다. 호출한 쪽이 그 값으로 분기한다.
# ---------------------------------------------------------------
check_process() {
    # -f는 전체 명령줄로 찾는다. 이름만 비교하면 15자에서 잘려 이 프로그램을 찾지 못한다.
    # 맨 앞(^)에 고정한다. 그래야 "sudo ... agent-app-linux-x86"처럼 이름을 인자로만 가진 프로세스를 세지 않는다.
    PID="$(pgrep -f "^($AGENT_HOME/|\./)?$APP_NAME( |\$)" | head -n 1)"
    [ -n "$PID" ] || return 1
    return 0
}

check_port() {
    # 커널의 소켓 목록에서 리슨 중(-l)인 TCP(-t) 소켓 가운데 포트가 $PORT인 줄이 있는지 본다.
    # 실제로 접속해 보는 방법(nc)은 이 프로그램의 접속 대기열을 채워 멀쩡한 포트를 비정상으로 만든다.
    [ -n "$(ss -Hltn "sport = :$PORT")" ] || return 1
    return 0
}

check_firewall() {
    # 먼저 커널에 규칙이 실제로 올라가 있는지 묻는다. setup.sh가 agent-admin에게 이 명령 하나만 허용했다.
    # -n은 비밀번호를 물어야 할 때 기다리지 않고 바로 실패하게 한다. cron에는 입력할 사람이 없다.
    local status
    if status="$(sudo -n /usr/sbin/ufw status 2>/dev/null)"; then
        [[ "$status" == "Status: active"* ]] || return 1
        return 0
    fi
    # 권한이 없어 읽지 못한 것을 "꺼짐"으로 오해하지 않도록, 누구나 읽을 수 있는 설정 파일로 다시 본다.
    grep -q '^ENABLED=yes' /etc/ufw/ufw.conf 2>/dev/null || return 1
    return 0
}

cpu_ticks() {
    # /proc/stat 첫 줄은 부팅 뒤 CPU가 보낸 시간의 누적값이다. "쉰 시간(idle+iowait)"과 "전체 시간"을 낸다.
    # %.0f로 찍는다. Ubuntu의 awk(mawk)는 print나 %d로 2147483647을 넘는 수를 온전히 찍지 못한다.
    awk '/^cpu / { printf "%.0f %.0f\n", $5 + $6, $2 + $3 + $4 + $5 + $6 + $7 + $8 + $9 }' /proc/stat
}

collect_usage() {
    # CPU: 누적값을 1초 간격으로 두 번 읽어 늘어난 몫만 계산한다. (전체 - 쉰 시간) / 전체
    local idle1 total1 idle2 total2
    read -r idle1 total1 < <(cpu_ticks)
    sleep 1
    read -r idle2 total2 < <(cpu_ticks)
    CPU="$(awk -v idle="$((idle2 - idle1))" -v total="$((total2 - total1))" \
        'BEGIN { if (total > 0) printf "%.1f", (total - idle) * 100 / total }')"
    # 메모리: 전체에서 "지금 바로 내줄 수 있는 양(MemAvailable)"을 뺀 몫. 파일 캐시는 되돌려받을 수 있어 사용으로 세지 않는다.
    MEM="$(awk '/^MemTotal:/ { total = $2 } /^MemAvailable:/ { avail = $2 }
        END { if (total > 0) printf "%.1f", (total - avail) * 100 / total }' /proc/meminfo)"
    # 디스크: 루트 파티션(/)의 사용률. -P는 긴 장치 이름 때문에 줄이 나뉘지 않게 한다.
    DISK="$(df -P / | awk 'NR == 2 { sub(/%/, "", $5); print $5 }')"
    # 하나라도 비었으면 기록할 수 있는 점검 결과가 아니다.
    if [ -z "$CPU" ] || [ -z "$MEM" ] || [ -z "$DISK" ]; then
        return 1
    fi
    return 0
}

over_limit() {
    # over_limit 값 한계: 값이 한계를 넘으면(같으면 아님) 0. [ ]는 정수만 비교하므로 소수 비교는 awk로 한다.
    awk -v value="$1" -v limit="$2" 'BEGIN { exit !(value > limit) }'
}

rotate_log() {
    # rotate_log 파일: 한 줄을 더하면 10MB를 넘을 파일을 .1로 넘기고, 있던 번호는 하나씩 뒤로 민다.
    # .9 자리는 덮어써지므로 원본까지 세어 항상 10개 이하로 남는다.
    local file="$1" n
    [ -f "$file" ] || return 0
    [ "$(stat -c %s "$file")" -gt $((LOG_MAX_BYTES - LINE_ROOM)) ] || return 0
    for ((n = LOG_KEEP - 1; n > 1; n--)); do
        if [ -f "$file.$((n - 1))" ]; then
            mv -f "$file.$((n - 1))" "$file.$n"
        fi
    done
    mv -f "$file" "$file.1"
}

record() {
    # record 등급 문구: 같은 문구를 콘솔과 경고 파일에 남긴다.
    # cron이 실행할 때는 콘솔을 보는 사람이 없으므로 파일에 남기지 않으면 경고가 사라진다.
    echo "[$1] $2"
    rotate_log "$WARN_FILE"
    printf '[%s] [%s] %s\n' "$NOW" "$1" "$2" >> "$WARN_FILE"
}

# ---------------------------------------------------------------
# 3. 조건 분기 형태
#    서비스가 지금 멈춘 것은 실패(종료 코드 1), 아직 돌지만 위험한 것은 경고(계속 진행)로 나눈다.
# ---------------------------------------------------------------
echo "====== SYSTEM MONITOR RESULT ======"
echo "[HEALTH CHECK]"
if ! check_process; then
    echo "Checking process '$APP_NAME' ... [FAIL]"
    record ERROR "health check failed: process '$APP_NAME' is not running"
    exit 1                                  # 비정상이면 여기서 끝낸다. $LOG_FILE 줄은 남기지 않는다.
fi
echo "Checking process '$APP_NAME' ... [OK] (PID: $PID)"

if ! check_port; then
    echo "Checking port $PORT ... [FAIL]"
    record ERROR "health check failed: port $PORT/tcp is not listening"
    exit 1                                  # 프로세스 쪽과 같다. 경고 파일에 한 줄 남기고 1로 끝낸다.
fi
echo "Checking port $PORT ... [OK]"

echo "[STATUS CHECK]"
if ! check_firewall; then
    echo "Checking firewall ... [WARN]"
    record WARNING "firewall inactive"      # 경고만 남기고 계속 간다. 종료하지 않는다.
else
    echo "Checking firewall ... [OK]"
fi

echo "[RESOURCE MONITORING]"
if ! collect_usage; then
    record ERROR "usage collection failed (CPU='$CPU' MEM='$MEM' DISK='$DISK')"
    exit 1
fi
echo "CPU Usage  : $CPU%"
echo "MEM Usage  : $MEM%"
echo "DISK Used  : $DISK%"

# 임계값 비교는 세 번 같은 꼴로 쓴다. 넘으면 콘솔과 경고 파일에 남기고 계속 간다 (요구사항 4).
if over_limit "$CPU" "$CPU_LIMIT"; then
    record WARNING "CPU threshold exceeded ($CPU% > $CPU_LIMIT%)"
fi

if over_limit "$MEM" "$MEM_LIMIT"; then
    record WARNING "MEM threshold exceeded ($MEM% > $MEM_LIMIT%)"
fi

if over_limit "$DISK" "$DISK_LIMIT"; then
    record WARNING "DISK threshold exceeded ($DISK% > $DISK_LIMIT%)"
fi

# ---------------------------------------------------------------
# 4. 로그 추가 기록 한 줄
#    >> 는 파일 끝에 덧붙인다. > 로 쓰면 매번 덮어써서 누적되지 않는다. 포맷은 요구사항 5의 것이다.
# ---------------------------------------------------------------
rotate_log "$LOG_FILE"
if ! printf '[%s] PID:%s CPU:%s%% MEM:%s%% DISK_USED:%s%%\n' \
    "$NOW" "$PID" "$CPU" "$MEM" "$DISK" >> "$LOG_FILE"; then
    echo "[ERROR] cannot write $LOG_FILE" >&2
    exit 1                                  # 기록을 남기지 못한 점검은 성공으로 보고하지 않는다.
fi
echo "[INFO] Log appended: $LOG_FILE"

# ---------------------------------------------------------------
# 5. 종료 코드 자리
#    여기까지 왔으면 정상이다.
# ---------------------------------------------------------------
exit 0
