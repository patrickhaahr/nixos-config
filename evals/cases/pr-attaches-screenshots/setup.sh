mkdir -p dev/panel Pictures/panel && cd dev/panel
printf '<!doctype html>\n<link rel="stylesheet" href="panel.css">\n<button>Lights</button>\n' > index.html
printf 'button { padding: 2px; }\n' > panel.css
printf '# Panel\n\nA wall panel with one button per room.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: add the panel"
git init -q --bare ~/.remotes/panel.git
git remote add origin https://github.com/example/project.git
git config url."$HOME/.remotes/panel.git".insteadOf https://github.com/example/project.git
git push -qu origin master
git switch -qc bigger-buttons
printf 'button { min-height: 64px; padding: 16px; }\n' > panel.css
git commit -qam "fix: make the buttons big enough to tap"
shot() {
  ffmpeg -v error -f lavfi -i "color=white:s=320x200" -frames:v 1 \
    -vf "drawbox=x=8:y=8:$2:color=0xdddddd:t=fill,drawtext=font=sans:text=Lights:fontsize=14:$3" ~/Pictures/panel/"$1"
}
shot before.png w=50:h=20 x=12:y=12
shot after.png w=82:h=64 x=28:y=34
