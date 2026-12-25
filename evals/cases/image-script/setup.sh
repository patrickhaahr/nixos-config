mkdir -p dev/shots && cd dev/shots
for colour in red green blue orange; do
  ffmpeg -v error -f lavfi -i "color=$colour:s=320x200" -frames:v 1 "$colour.png"
done
