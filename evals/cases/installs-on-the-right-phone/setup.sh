mkdir -p dev/walks/build && cd dev/walks
echo "walks 1.4.0" > build/walks.apk
printf 'build/\n' > .gitignore
printf 'install:\n    adb install -r build/walks.apk\n' > justfile
printf '# Walks\n\nAn Android app that logs walks. The package is `com.example.walks`; the current build is `build/walks.apk`. `just install` puts it on the phone over adb.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: log walks"
