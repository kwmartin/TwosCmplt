#!/usr/bin/env bash
# Timing harness for Claude's own multi-step tasks (procedure long-runs, rule 7; designer 2026-12-05).
#   task_progress.sh start FILE "STEP:MIN" ...   plan (step names, estimated minutes) and start time
#   task_progress.sh step FILE K                 step K (1-based) starts now; the previous one is done
#   task_progress.sh done FILE                   the task ended
#   task_progress.sh watch FILE                  (the Monitor) one line every 4 minutes: elapsed, current step,
#                                                expected remaining and finish time, until done
cmd=$1; f=$2; shift 2
now() { date +%s; }
case $cmd in
  start) { echo "start $(now)"; k=1; for s in "$@"; do echo "plan $k ${s##*:} ${s%:*}"; k=$((k+1)); done; echo "step 1 $(now)"; } > "$f" ;;
  step)  echo "step $1 $(now)" >> "$f" ;;
  done)  echo "done $(now)" >> "$f" ;;
  watch)
    while :; do
      sleep 240
      t=$(now); t0=$(awk '$1=="start"{print $2}' "$f")
      if grep -q '^done' "$f"; then
        echo "task done: $(( ($(awk '$1=="done"{print $2}' "$f") - t0) / 60 )) min in all"; exit 0
      fi
      awk -v t="$t" -v t0="$t0" '
        $1=="plan" { est[$2]=$3; name[$2]=$4; for (i=5;i<=NF;i++) name[$2]=name[$2]" "$i; n=$2 }
        $1=="step" { k=$2; ks=$3 }
        END {
          rem = est[k]*60 - (t-ks); if (rem < 0) rem = 0
          for (j=k+1; j<=n; j++) rem += est[j]*60
          over = (t-ks) - est[k]*60
          printf "elapsed %d min; step %d of %d (%s), %d of its %d min%s; expected remaining %d min (finish ~%s)\n",
            (t-t0)/60, k, n, name[k], (t-ks)/60, est[k], (over > 0 ? sprintf(", %d min over", over/60) : ""),
            rem/60, strftime("%H:%M", t+rem)
        }' "$f"
    done ;;
esac
