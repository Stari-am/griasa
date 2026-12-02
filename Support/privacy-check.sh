#!/bin/zsh
# Watches what Griasa connects to, and says so plainly.
#
#   Support/privacy-check.sh [seconds] [process name]
#
# It samples the open network sockets of the running app and of the programs it
# starts (the speech and language servers), five times a second for the time
# you give it — 60 seconds by default — and reports every connection that does
# not stay on this Mac. Record a meeting, or dictate, while it runs.
#
# Exit status: 0 if nothing left the Mac, 1 if something did, 2 if the app is
# not running.
#
# What this can and cannot show. It sees a connection that is open when it
# samples. One that opens and closes within a fifth of a second can be missed,
# and a lookup of a name is not a connection. So a clean result is evidence, not
# proof; for proof, run the same thing under a network monitor that logs every
# packet (Little Snitch, or `sudo tcpdump -i any host not 127.0.0.1`) at the same
# time. A result with entries in it is conclusive: those connections happened.
#
# It reads nothing but socket addresses. It does not see what was sent.
set -u
WATCH=${1:-60}
NAME=${2:-Griasa}

roots=("${(@f)$(pgrep -x "$NAME")}")
if [[ -z "${roots[1]:-}" ]]; then
    echo "$NAME is not running. Start it, then run this again."
    exit 2
fi

seen="$(mktemp)"; trap 'rm -f "$seen"' EXIT
end=$(( $(date +%s) + WATCH ))
echo "Watching $NAME (pid ${(j:, :)roots}) and its helpers for ${WATCH}s…"

collect_pids() {
    local all=("${roots[@]}") next
    local frontier=("${roots[@]}")
    while (( ${#frontier[@]} )); do
        next=()
        for p in "${frontier[@]}"; do
            next+=("${(@f)$(pgrep -P "$p" 2>/dev/null)}")
        done
        next=("${(@)next:#}")
        all+=("${next[@]}")
        frontier=("${next[@]}")
    done
    print -r -- "${(j:,:)all}"
}

while (( $(date +%s) < end )); do
    pids="$(collect_pids)"
    [[ -n "$pids" ]] && lsof -nP -i -a -p "$pids" -F pcn 2>/dev/null | awk '
        /^p/ { next }
        /^c/ { cmd = substr($0, 2); next }
        /^n/ { print cmd "\t" substr($0, 2) }
    ' >> "$seen"
    sleep 0.2
done

# Local means the connection ends on this Mac: loopback addresses only. A
# listening socket on every interface (*:port) is not local either, since another
# machine on the network could reach it.
awk -F'\t' '
    function is_local(addr) {
        return addr ~ /^127\./ || addr ~ /^\[?::1\]?(:|$)/ || addr ~ /^\[?::1\]?:/
    }
    {
        cmd = $1; name = $2
        n = split(name, parts, "->")
        remote = (n == 2) ? parts[2] : ""
        local_part = parts[1]
        if (n == 2) { local = is_local(remote) } else { local = is_local(local_part) }
        key = cmd "\t" name
        if (local) { loopback[cmd]++ ; next }
        if (!(key in out)) { out[key] = 1; order[++count] = key }
    }
    END {
        for (c in loopback) printf "  stayed on this Mac: %-18s (%d samples)\n", c, loopback[c]
        print ""
        if (count == 0) {
            print "Nothing left the Mac in the time watched."
            exit 0
        }
        print "These connections did NOT stay on this Mac:"
        for (i = 1; i <= count; i++) { split(order[i], kv, "\t"); printf "  %-18s %s\n", kv[1], kv[2] }
        print ""
        print "Look each address up (for example `host <address>`) to see who it belongs to."
        print "Expected, and only when you used the feature: model downloads (Hugging Face),"
        print "the update check (GitHub), a cloud AI provider you chose, Granola when you"
        print "run the importer."
        exit 1
    }
' "$seen"
