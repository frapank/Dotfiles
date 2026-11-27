# shellcheck shell=sh

# job, days between runs, what it needs before it starts (the need_ functions)
JOBTAB='
home       1   home_subvol
thumbs     1   session
trash      1   session
update     1   session apt battery disk
disks      7
kernels    7   apt
packages   7   apt
firmware   7
integrity  7   apt
cves       7
vesktop    1   session
scrub      30  ac no_scrub
blocklist  1
'
JOBS=$(printf '%s\n' "$JOBTAB" | awk 'NF { printf "%s%s", s, $1; s = " " }')

valid_job() {
    case " $JOBS " in *" $1 "*) return 0 ;; esac
    return 1
}

# sets r_days and r_needs for job $1
job_row() {
    while read -r r_job r_days r_needs; do
        [ "$r_job" = "$1" ] && return 0
    done <<ROWS
$JOBTAB
ROWS
    r_days=1 r_needs=
    return 1
}

interval() {
    job_row "$1"
    echo $((r_days * DAY))
}

process_start() {
    [ -r "/proc/$1/stat" ] || return 1
    awk '{ sub(/^.*\) /, ""); print $20 }' "/proc/$1/stat"
}

load_job() {
    m_state=never m_attempt=0 m_success=0 m_finished=0 m_duration=0 m_pid=0 m_start=0 m_boot= m_reason=
    if [ -r "$STATE/jobs/$1/state" ]; then
        while IFS='=' read -r key value; do
            case $key in
            state) case $value in running | ok | postponed | failed | interrupted) m_state=$value ;; esac ;;
            attempt | success | finished | duration | pid | start)
                case $value in '' | *[!0-9]*) continue ;; esac
                [ "${#value}" -le 12 ] || continue
                case $key in
                attempt) m_attempt=$value ;;
                success) m_success=$value ;;
                finished) m_finished=$value ;;
                duration) m_duration=$value ;;
                pid) m_pid=$value ;;
                start) m_start=$value ;;
                esac
                ;;
            boot) m_boot=$value ;;
            reason) m_reason=$value ;;
            esac
        done <"$STATE/jobs/$1/state"
    fi
    if [ "$m_state" = running ]; then
        if [ "$m_pid" = 0 ] || [ "$m_boot" != "$(cat /proc/sys/kernel/random/boot_id)" ] ||
            [ "$m_start" != "$(process_start "$m_pid" 2>/dev/null)" ]; then
            m_state=interrupted m_reason='Previous run was interrupted'
        fi
    fi
    if [ "$m_state" = running ]; then
        m_duration=$(($(date +%s) - m_attempt))
        [ "$m_duration" -ge 0 ] || m_duration=0
        m_next=0
    elif [ "$m_state" = interrupted ] || [ "$m_attempt" = 0 ]; then
        m_next=0
    elif [ "$m_state" = ok ]; then
        m_next=$((m_success + $(interval "$1") - 1800))
        [ "$m_success" -le "$(date +%s)" ] || m_next=0
    else
        m_next=$((m_finished + 3600 - 1800))
        [ "$m_finished" -le "$(date +%s)" ] || m_next=0
    fi
}

save_job() {
    m_tmp=$(mktemp "$STATE/jobs/$1/state.XXXXXX") || return 1
    {
        printf 'state=%s\nattempt=%s\nsuccess=%s\nfinished=%s\nduration=%s\n' \
            "$m_state" "$m_attempt" "$m_success" "$m_finished" "$m_duration"
        printf 'pid=%s\nstart=%s\nboot=%s\nreason=%s\n' \
            "$m_pid" "$m_start" "$m_boot" "$m_reason"
    } >"$m_tmp" && mv -f -- "$m_tmp" "$STATE/jobs/$1/state"
}

# the reason goes in the line job() logs at the end
postpone() {
    if valid_job "${MAINT_JOB:-}"; then
        printf '%s\n' "$*" >"$STATE/jobs/$MAINT_JOB/reason"
    else
        log "update: $*"
    fi
}

# each need prints why the job cannot start: 2 when it can later, 1 when it needs fixing
need_session() {
    pgrep -xo g0wm >/dev/null && return 0
    echo 'No desktop session'
    return 2
}

need_apt() {
    apt_busy || return 0
    echo 'APT is running'
    return 2
}

need_battery() {
    b=$(battery)
    [ -n "$b" ] && [ "$b" -le "$BATTERY_MIN" ] || return 0
    echo "Battery at $b%"
    return 2
}

need_disk() {
    used=$(df --output=pcent / | tail -n1 | tr -dc 0-9)
    case $used in '' | *[!0-9]*)
        echo 'Cannot read free disk space'
        return 1
        ;;
    esac
    [ "$((100 - used))" -lt "$MIN_FREE" ] || return 0
    echo "Root filesystem is $used% full"
    return 1
}

need_home_subvol() {
    [ "$(stat -f -c %T /home)" = btrfs ] && btrfs subvolume show /home >/dev/null 2>&1 && return 0
    echo 'Home is not a Btrfs subvolume'
    return 1
}

need_ac() {
    [ "${SCRUB_FORCE:-0}" = 0 ] || return 0
    on_ac && return 0
    echo 'On battery'
    return 2
}

need_no_scrub() {
    btrfs scrub status / 2>/dev/null | grep -q 'Status:.*running' || return 0
    echo 'Scrub is already running'
    return 2
}

# prints why a job cannot run on this system: it is left out of the runs
missing() {
    case $1 in
    blocklist) [ ! -x /usr/local/sbin/dns-blocklist ] || return 1 ;;
    *) return 1 ;;
    esac
    echo 'DNS blocklist helper is not installed'
}

ready() {
    missing "$1" && return 2
    job_row "$1"
    for r_need in $r_needs; do
        "need_$r_need" || return
    done
    return 0
}

due() {
    if [ "$1" = netwait ]; then
        [ -e "$STATE/netwait" ] || return 0
        [ "$(($(date +%s) - $(stat -c %Y "$STATE/netwait")))" -ge "$(($2 - 1800))" ]
        return $?
    fi
    load_job "$1"
    [ "$m_state" != running ] && [ "$m_next" -le "$(date +%s)" ]
}

public() (
    mkdir -p "$STATE" || exit 1
    exec 8>"$STATE/public.lock"
    flock 8 || exit 1
    pubtmp=$(mktemp "$PUBLIC.XXXXXX") || exit 1
    trap 'rm -f -- "$pubtmp"' EXIT
    pubfail= pubrunning= pubpostponed=
    {
        for pubj in $JOBS; do
            load_job "$pubj"
            case $m_state in
            failed | interrupted) pubfail="$pubfail $pubj" ;;
            running) pubrunning="$pubrunning $pubj" ;;
            postponed) pubpostponed="$pubpostponed $pubj" ;;
            esac
            case $pubj in update | scrub) [ "$m_success" = 0 ] || printf '%s=%s\n' "$pubj" "$m_success" ;; esac
            printf 'job_%s_state=%s\njob_%s_success=%s\njob_%s_attempt=%s\n' \
                "$pubj" "$m_state" "$pubj" "$m_success" "$pubj" "$m_attempt"
            printf 'job_%s_next=%s\njob_%s_duration=%s\n' "$pubj" "$m_next" "$pubj" "$m_duration"
        done
        printf 'home=%s\n' "$(snapshots "$SNAPDIR" home 2>/dev/null | wc -l)"
        printf 'root=%s\n' "$(snapshots "$ROOTSNAP" root 2>/dev/null | wc -l)"
        printf 'failed=%s\nrunning=%s\npostponed=%s\n' "${pubfail# }" "${pubrunning# }" "${pubpostponed# }"
    } >"$pubtmp" && chmod 0644 "$pubtmp" && mv -f -- "$pubtmp" "$PUBLIC"
)

job() {
    j_name=$1
    mkdir -p "$STATE/jobs/$j_name" || return 1
    load_job "$j_name"
    m_attempt=$(date +%s) m_finished=0 m_duration=0 m_state=running m_reason=
    : >"$STATE/jobs/$j_name/reason"
    : >"$STATE/jobs/$j_name/log"
    m_pid=$(exec sh -c 'printf "%s" "$PPID"')
    m_start=$(process_start "$m_pid") || return 1
    m_boot=$(cat /proc/sys/kernel/random/boot_id)
    save_job "$j_name" || return 1
    public || return 1
    log "$j_name: start"
    (
        MAINT_JOB=$j_name
        export MAINT_JOB
        reason=$(ready "$j_name")
        check=$?
        if [ "$check" != 0 ]; then
            postpone "$reason"
            exit "$check"
        fi
        "job_$j_name"
    ) >"$STATE/jobs/$j_name/log" 2>&1 &
    j_worker=$!
    tail --pid="$j_worker" -s 0.1 -n +1 -f "$STATE/jobs/$j_name/log" &
    j_tail=$!
    wait "$j_worker"
    j_rc=$?
    wait "$j_tail" || :
    m_finished=$(date +%s)
    m_duration=$((m_finished - m_attempt))
    [ "$m_duration" -ge 0 ] || m_duration=0
    m_reason=$(cat "$STATE/jobs/$j_name/reason")
    if [ -z "$m_reason" ]; then
        m_reason=$(tail -n 1 "$STATE/jobs/$j_name/log")
        m_reason=${m_reason#"$j_name: "}
    fi
    m_reason=$(printf '%s' "$m_reason" | tr '\n\r\t' '   ' | tr -cd '[:print:]' | cut -c 1-240)
    case $j_rc in
    0)
        m_state=ok m_success=$m_finished
        log "$j_name: ok in $(dur "$m_duration")"
        ;;
    2)
        m_state=postponed
        [ -n "$m_reason" ] || m_reason='Waiting for prerequisites'
        TIMER_NEXT=$(timer_next)
        log "$j_name: postponed until $(when "$(next_run $((m_finished + 1800)))"): $m_reason"
        ;;
    129 | 130 | 137 | 143)
        m_state=interrupted m_reason="Interrupted (exit status $j_rc)"
        log "$j_name: interrupted (exit status $j_rc)"
        ;;
    *)
        m_state=failed
        [ -n "$m_reason" ] || m_reason="Exited with status $j_rc"
        log "$j_name: FAILED after $(dur "$m_duration"): $m_reason"
        ;;
    esac
    save_job "$j_name" || return 1
    # Keep only the latest log, capped at 256 KiB after the job finishes.
    j_log=$(mktemp "$STATE/jobs/$j_name/log.XXXXXX") || return 1
    tail -c 262144 "$STATE/jobs/$j_name/log" >"$j_log" && mv -f -- "$j_log" "$STATE/jobs/$j_name/log"
    public || return 1
    case $j_rc in
    0 | 2) return 0 ;;
    *)
        [ "$j_rc" = 3 ] || notify critical 󰖷 "Maintenance failed" "$j_name: $m_reason" \
            retry=Retry as_user foot --hold -- doas /usr/local/sbin/maint retry "$j_name"
        return 1
        ;;
    esac
}

locked() {
    mkdir -p "$STATE" || return 1
    exec 9>"$STATE/lock"
    flock -n 9 || {
        log 'maint is already running'
        return 1
    }
}

run_due() {
    run_rc=0
    public || return 1
    grub_quiet || run_rc=1
    for run_job in $JOBS; do
        missing "$run_job" >/dev/null && continue
        if due "$run_job"; then job "$run_job" || run_rc=1; fi
    done
    public || run_rc=1
    return "$run_rc"
}

retry() (
    retry_explicit=$*
    mkdir -p "$STATE" || exit 1
    exec 9>"$STATE/lock"
    if ! flock -n 9; then
        log 'Retry queued; waiting for the current maintenance run.'
        flock 9 || exit 1
    fi
    retry_jobs=$retry_explicit
    if [ -z "$retry_jobs" ]; then
        for retry_job in $JOBS; do
            load_job "$retry_job"
            case $m_state in failed | interrupted) retry_jobs="$retry_jobs $retry_job" ;; esac
        done
    fi
    [ -n "$retry_jobs" ] || {
        log 'No failed jobs to retry.'
        exit 0
    }
    retry_rc=0
    for retry_job in $retry_jobs; do
        FORCE=1 job "$retry_job" || retry_rc=1
    done
    exit "$retry_rc"
)

when() {
    if [ "$1" = 0 ]; then printf never; else date -d "@$1" '+%F %R'; fi
}

dur() {
    if [ "$1" -lt 60 ]; then
        echo "${1}s"
    elif [ "$1" -lt 3600 ]; then
        echo "$(($1 / 60))m $(($1 % 60))s"
    else
        echo "$(($1 / 3600))h $(($1 % 3600 / 60))m"
    fi
}

# when maint.timer passes next, empty when it is not active
timer_next() {
    tn=$(systemctl show -P NextElapseUSecRealtime maint.timer 2>/dev/null) || return 0
    [ -z "$tn" ] || date -d "$tn" +%s 2>/dev/null || :
}

# the pass of the timer that runs what is due at $1: one an hour from TIMER_NEXT
next_run() {
    nr=${TIMER_NEXT:-}
    if [ -z "$nr" ]; then
        [ "$1" -gt "$(date +%s)" ] && echo "$1" || date +%s
        return 0
    fi
    while [ "$nr" -lt "$1" ]; do nr=$((nr + 3600)); done
    echo "$nr"
}

status() {
    status_jobs=${1:-$JOBS}
    TIMER_NEXT=$(timer_next)
    printf '%-10s %-12s %-16s %-16s %s\n' JOB STATE 'LAST SUCCESS' 'NEXT RUN' DETAILS
    for status_job in $status_jobs; do
        load_job "$status_job"
        if [ "$m_state" = running ]; then
            next=running
        elif [ -z "$TIMER_NEXT" ] && [ "$m_next" -le "$(date +%s)" ]; then
            next=now
        else
            next=$(when "$(next_run "$m_next")")
        fi
        printf '%-10s %-12s %-16s %-16s %s\n' "$status_job" "$m_state" "$(when "$m_success")" "$next" "$m_reason"
        if [ $# -gt 0 ]; then
            printf 'Last attempt: %s\nFinished: %s\nDuration: %s\n' "$(when "$m_attempt")" "$(when "$m_finished")" "$(dur "$m_duration")"
        fi
    done
    if [ -n "$TIMER_NEXT" ]; then
        printf '\nNext check: %s\n' "$(when "$TIMER_NEXT")"
    else
        printf '\nmaint.timer is not active: nothing runs by itself\n'
    fi
    if [ $# -eq 0 ]; then
        printf '\nSnapshots of %s\n' "$SNAPDIR"
        snapshots "$SNAPDIR" home 2>/dev/null || :
        printf '\nSnapshots of %s\n' "$ROOTSNAP"
        snapshots "$ROOTSNAP" root 2>/dev/null || :
        if command -v btrfs >/dev/null; then
            printf '\n'
            btrfs scrub status / 2>/dev/null | grep -E '^(Scrub started|Status|Error summary)' || :
        fi
    fi
    return 0
}

plan() {
    TIMER_NEXT=$(timer_next)
    printf '%-10s %-12s %s\n' JOB ACTION REASON
    for plan_job in ${1:-$JOBS}; do
        load_job "$plan_job"
        if plan_reason=$(missing "$plan_job"); then
            printf '%-10s %-12s %s\n' "$plan_job" unavailable "$plan_reason"
        elif [ "$m_state" = running ]; then
            printf '%-10s %-12s %s\n' "$plan_job" running 'Already running'
        elif [ "$m_next" -gt "$(date +%s)" ]; then
            printf '%-10s %-12s %s\n' "$plan_job" wait "Next due: $(when "$m_next"), runs at $(when "$(next_run "$m_next")")"
        else
            plan_reason=$(ready "$plan_job")
            plan_code=$?
            case $plan_code in 0)
                plan_action=run
                plan_reason="Due, runs at $(when "$(next_run "$m_next")"); network and package checks happen then"
                ;;
            2) plan_action=postpone ;; *) plan_action=blocked ;; esac
            printf '%-10s %-12s %s\n' "$plan_job" "$plan_action" "$plan_reason"
        fi
    done
}

job_logs() {
    if [ $# = 0 ]; then exec /usr/local/bin/logs service maint; fi
    if [ -r "$STATE/jobs/$1/log" ]; then
        if [ -t 1 ]; then less +G -- "$STATE/jobs/$1/log"; else cat -- "$STATE/jobs/$1/log"; fi
    else
        printf 'No saved log for %s yet. See logs service maint for older runs.\n' "$1"
    fi
}
