set -eu
guard=$1
export HOME=$PWD
git init -q
printf '# original\nvalue = 1\n' > sample.py
git add sample.py
git -c user.email=test@example.com -c user.name=test commit -qm "test: fixture"
printf '# original\nvalue = 2\n' > sample.py
git add sample.py
printf '# replacement\nvalue = 2\n' > sample.py
"$guard"
git add sample.py
printf 'value = 2\n' > sample.py
if "$guard"; then exit 1; fi
git add sample.py
printf 'generated.py linguist-generated\n' > .gitattributes
printf '# generated\n' > generated.py
git add .gitattributes generated.py
"$guard"
printf 'const s = "// text";\n' > "new file.ts"
git add "new file.ts"
"$guard"
printf '// comment\n' >> "new file.ts"
git add "new file.ts"
if "$guard"; then exit 1; fi
