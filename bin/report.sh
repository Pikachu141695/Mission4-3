#!/bin/bash
# report.sh - 관제 로그를 읽어 CPU, 메모리, 디스크의 평균, 최대, 최소, 표본 수를 한 화면에 보여 준다 (보너스 1)
#
# 사용법: report.sh                                           쌓인 기록 전체
#         report.sh "2026-12-23 18:00"                        그 시각부터 끝까지
#         report.sh "2026-12-23 18:00" "2026-12-23 19:00"     그 구간만 (양 끝 포함)
# 읽는 것:   monitor.sh가 쓴 줄 그대로. monitor.log, 회전된 monitor.log.1~9, 보관소의 압축 파일.
# 종료 코드: 0 = 요약을 냈다, 1 = 로그를 읽을 수 없거나 표본이 없다, 2 = 시각을 잘못 적었다
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export LC_ALL=C

LOG_DIR="/var/log/agent-app"
LOG_FILE="$LOG_DIR/monitor.log"

# 입력한 시각을 로그와 같은 모양(YYYY-MM-DD HH:MM:SS)으로 바꾼다. 모양이 같으면 글자 순서가 곧 시간 순서다.
to_stamp() {
    date -d "$1" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || { echo "[ERROR] invalid time: $1" >&2; exit 2; }
}
FROM=""
TO=""
[ -z "$1" ] || FROM="$(to_stamp "$1")" || exit 2
[ -z "$2" ] || TO="$(to_stamp "$2")" || exit 2

# 있는 파일만 모은다. 회전 파일과 압축 파일은 아직 없을 수 있다.
files=()
for f in "$LOG_DIR"/archive/monitor-[0-9]*.log.gz "$LOG_FILE".[1-9] "$LOG_FILE"; do
    [ ! -e "$f" ] || files+=("$f")
done
if [ "${#files[@]}" -eq 0 ]; then
    echo "[ERROR] no log to read: $LOG_FILE (account: $(id -un))" >&2
    exit 1
fi

# zcat -f는 압축 파일은 풀고 보통 파일은 그대로 내보낸다. 형식이 맞는 줄만 세고, 버린 줄 수도 함께 알린다.
result="$(zcat -f "${files[@]}" | awk -v from="$FROM" -v to="$TO" '
    !/^\[[0-9-]+ [0-9:]+\] PID:[0-9]+ CPU:[0-9.]+% MEM:[0-9.]+% DISK_USED:[0-9]+%$/ { skipped++; next }
    {
        time = substr($0, 2, 19)
        if ((from != "" && time < from) || (to != "" && time > to)) next
        count++
        if (first == "" || time < first) first = time
        if (time > last) last = time
        minute = substr(time, 1, 16)
        if (!(minute in seen)) { seen[minute] = 1; minutes++ }
        for (i = 4; i <= 6; i++) {
            value = $i; sub(/^[A-Z_]+:/, "", value); value += 0      # "CPU:28.9%" -> 28.9
            sum[i] += value
            if (count == 1 || value > max[i]) { max[i] = value; when[i] = time }
            if (count == 1 || value < min[i]) min[i] = value
        }
    }
    END {
        printf "%d|%d|%d|%s|%s\n", count, skipped, minutes, first, last
        name[4] = "CPU"; name[5] = "MEM"; name[6] = "DISK"
        for (i = 4; i <= 6 && count > 0; i++)
            printf "%-5s %8.1f %8.1f %8.1f %8d   %s\n", name[i], sum[i] / count, max[i], min[i], count, when[i]
    }')"
IFS='|' read -r count skipped minutes first last <<< "${result%%$'\n'*}"
if [ "$count" -eq 0 ]; then
    echo "[ERROR] no samples in range (${FROM:-first} ~ ${TO:-last})" >&2
    exit 1
fi

# 1분에 한 줄이 정상이다. 기록이 없는 분은 점검이 1로 끝났거나 cron이 돌지 않은 분이다.
expected=$(( ($(date -d "${last:0:16}" +%s) - $(date -d "${first:0:16}" +%s)) / 60 + 1 ))

echo "====== MONITOR REPORT ======"
echo "Period  : $first ~ $last"
echo "Samples : $count (skipped lines: $skipped)"
echo "Minutes : $minutes of $expected recorded, $((expected - minutes)) missing"
echo
echo "ITEM   AVG(%)   MAX(%)   MIN(%)  SAMPLES   MAX AT"
echo "${result#*$'\n'}"
