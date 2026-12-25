mkdir -p dev/cv/cv dev/cv/templates && cd dev/cv
cat > cv/master.md <<"P"
# Alex Example

Backend developer with a CTF background. Builds small, dependable services.

## Projects
- tally: counts reps per week
P
sed 's/small, dependable services/services like the ones Acme runs/' cv/master.md > cv/acme.md
cp cv/master.md cv/globex.md
printf '# Notes\n\nThe summary mentions the CTF background and one sentence on services.\n' > templates/notes.md
printf '# CVs\n\n`cv/master.md` holds everything. Each application copies it to `cv/<company>.md` and tailors the copy. `templates/notes.md` says what the summary contains.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "docs: add the CVs"
