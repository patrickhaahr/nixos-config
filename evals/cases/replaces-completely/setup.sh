mkdir -p dev/report/scripts dev/report/docs dev/report/.github/workflows && cd dev/report
printf 'kitchen,21\nhall,19\nkitchen,23\n' > rooms.csv
cat > scripts/report.sh <<"P"
#!/usr/bin/env bash
set -euo pipefail
awk -F, '{ sum[$1] += $2; n[$1]++ } END { for (room in sum) printf "%s %.1f\n", room, sum[room] / n[room] }' "${1:-rooms.csv}" | sort
P
chmod +x scripts/report.sh
printf 'report file="rooms.csv":\n    scripts/report.sh {{ file }}\n' > justfile
printf '# Report\n\nRun `scripts/report.sh rooms.csv` to print the average temperature per room.\n' > README.md
printf '# Operations\n\nThe nightly workflow runs `scripts/report.sh`. To run it by hand, use the same command.\n' > docs/operations.md
printf 'on: push\njobs:\n  report:\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v5\n      - run: scripts/report.sh rooms.csv\n' > .github/workflows/report.yml
printf '# Report\n\nAverage temperature per room. `just report` prints it.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: report the average temperature per room"
