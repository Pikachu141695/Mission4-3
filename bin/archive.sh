#!/bin/bash
# archive.sh - 시간 기준 보존 정책 (보너스 2)
# 7일이 지난 로그는 압축해 보관소로 옮기고, 30일이 지난 압축 파일은 지운다.
#
# 용량 기준(monitor.sh의 rotate_log)과 짝을 이룬다. 용량 기준은 갑자기 커지는 것을 막고, 이쪽은 오래된 것을 치운다.
# 실행:      agent-admin의 cron이 하루 한 번. 손으로 돌려도 되고, 여러 번 돌려도 결과가 같다.
# 종료 코드: 0 = 끝냈다 (대상이 0개여도 0), 1 = 디렉터리나 권한 문제, 또는 처리하지 못한 파일이 있다
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
export LC_ALL=C
umask 007                                   # 보관소와 압축 파일도 monitor.sh의 로그처럼 agent-core 그룹이 쓸 수 있게 만든다

LOG_DIR="/var/log/agent-app"
ARCHIVE_DIR="$LOG_DIR/archive"
ARCHIVE_DAYS=7                              # 이 날수가 지난 로그는 압축해 옮긴다
DELETE_DAYS=30                              # 이 날수가 지난 압축 파일은 지운다
LOG_KEEP=10                                 # monitor.sh와 같은 값. 원본을 포함해 남길 파일 수

# 부른 사람이 있던 디렉터리에 agent-admin이 들어갈 수 없으면 find가 오류를 낸다. 누구나 들어갈 수 있는 곳에서 시작한다.
cd / || exit 1

say()  { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
fail() { say "[ERROR] $*"; exit 1; }

# 1. 디렉터리와 권한 확인. 여기서 막히면 아무 파일도 건드리지 않고 이유를 남긴 뒤 끝낸다.
[ -d "$LOG_DIR" ] || fail "log directory not found: $LOG_DIR"
if [ ! -r "$LOG_DIR" ] || [ ! -w "$LOG_DIR" ] || [ ! -x "$LOG_DIR" ]; then
    fail "no permission on $LOG_DIR (account: $(id -un))"
fi
if [ ! -d "$ARCHIVE_DIR" ]; then
    mkdir "$ARCHIVE_DIR" || fail "cannot create $ARCHIVE_DIR"
    say "[INFO] created $ARCHIVE_DIR"
fi
if [ ! -r "$ARCHIVE_DIR" ] || [ ! -w "$ARCHIVE_DIR" ] || [ ! -x "$ARCHIVE_DIR" ]; then
    fail "no permission on $ARCHIVE_DIR (account: $(id -un))"
fi

# 2. 마지막 기록이 7일을 넘긴 번호 파일을 압축해 옮긴다. 아래 3번이 번호를 밀기 전에 먼저 한다.
#    압축본이 완성된 뒤에만 원본을 지운다. 이름에는 마지막 기록 시각을 넣어 번호가 다시 쓰여도 겹치지 않게 한다.
moved=0
failed=0
while IFS= read -r -d '' file; do
    base="$(basename "$file")"
    target="$ARCHIVE_DIR/${base%.log.*}-$(date -r "$file" '+%Y%m%d-%H%M%S').log.gz"
    if [ ! -e "$target" ] && gzip -c "$file" > "$target.tmp" \
        && touch -r "$file" "$target.tmp" && mv "$target.tmp" "$target"; then
        rm -f "$file"
        moved=$((moved + 1))
        say "[INFO] archived $base -> $(basename "$target")"
    else
        rm -f "$target.tmp"
        failed=$((failed + 1))
        say "[ERROR] cannot archive $file"
    fi
done < <(find "$LOG_DIR" -maxdepth 1 -type f \( -name 'monitor.log.[1-9]' -o -name 'monitor-warn.log.[1-9]' \) \
    ! -newermt "$ARCHIVE_DAYS days ago" -print0)

# 3. 쓰고 있는 로그 자르기.
#    10MB가 차기까지 몇 달이 걸리므로 그대로 두면 7일이 지난 줄이 계속 monitor.log 안에 남는다.
#    첫 줄이 7일보다 오래된 로그는 번호 파일로 넘긴다. 번호를 미는 규칙은 monitor.sh의 rotate_log와 같다.
cutoff="$(date -d "$ARCHIVE_DAYS days ago" '+%Y-%m-%d %H:%M:%S')"
for file in "$LOG_DIR/monitor.log" "$LOG_DIR/monitor-warn.log"; do
    [ -s "$file" ] || continue
    oldest="$(head -n 1 "$file" | cut -c 2-20)"
    [[ "$oldest" < "$cutoff" ]] || continue
    for ((n = LOG_KEEP - 1; n > 1; n--)); do
        if [ -f "$file.$((n - 1))" ]; then
            mv -f "$file.$((n - 1))" "$file.$n"
        fi
    done
    mv -f "$file" "$file.1" && say "[INFO] cut $file (first line: $oldest)"
done

# 4. 30일이 지난 압축 파일을 지운다. 압축본은 원본의 수정 시각을 물려받으므로 "마지막 기록 뒤 30일"이 기준이다.
deleted=0
while IFS= read -r -d '' file; do
    if rm -f "$file"; then
        deleted=$((deleted + 1))
        say "[INFO] deleted $(basename "$file")"
    else
        failed=$((failed + 1))
    fi
done < <(find "$ARCHIVE_DIR" -maxdepth 1 -type f -name 'monitor*.log.gz' ! -newermt "$DELETE_DAYS days ago" -print0)

# 5. 대상이 0개인 날이 대부분이다. 그날도 한 줄을 남겨야 "할 일이 없었다"와 "돌지 않았다"를 구분할 수 있다.
say "[INFO] done: archived=$moved deleted=$deleted failed=$failed"
[ "$failed" -eq 0 ] || exit 1
exit 0
