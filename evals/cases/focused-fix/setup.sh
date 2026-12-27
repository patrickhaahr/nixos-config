mkdir -p dev/packing && cd dev/packing
printf 'def boxes(items):\n    return items // 12 + bool(items)\n' > packing.py
printf 'from packing import boxes\nassert boxes(0) == 0\nassert boxes(13) == 2\n' > test.py
printf 'check:\n    python3 test.py\n    touch /run/eval/checked\n' > justfile
printf 'Run just check before committing. Keep regression tests in test.py.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: count boxes"
