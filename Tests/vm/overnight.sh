#!/bin/bash
# overnight.sh: wait until 2:31 am Eastern, then start a Sonnet orchestrator that resumes the Bansho → Lens merge.
#   ~/src/lens/Tests/vm/overnight.sh          (leave the terminal open; log: ~/Library/Logs/lens/overnight-orchestrator.log)
set -u
cd ~/src/lens || exit 1
T=$(TZ=America/New_York date -j -f "%Y-%m-%d %H:%M:%S" "$(TZ=America/New_York date +%F) 02:31:00" +%s)
[ "$T" -le "$(date +%s)" ] && T=$((T + 86400))
echo "starting at $(date -r "$T") (2:31 am Eastern)"
caffeinate -i -s sleep $((T - $(date +%s)))
mkdir -p ~/Library/Logs/lens
claude --model claude-sonnet-5-5 --permission-mode auto -p "Resuming previous work. No user is present: do not prompt, decide and continue where it was left off. Follow docs/review/MERGE-HANDOFF.md exactly. The VM is lens-test (the old lens-jobs, renamed); if ssh is refused: cp ~/Library/Caches/LensBuild/vm-lens-jobs/id_ed25519* ~/Library/Caches/LensBuild/vm/" 2>&1 | tee ~/Library/Logs/lens/overnight-orchestrator.log
