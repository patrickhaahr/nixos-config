toplevel=$1
spec=$(readlink -f "$toplevel/specialisation/$SPECIALISATION")
dst="$ESP/EFI/cachyos-eac"

sbverify --cert "$CA" "$spec/kernel" >/dev/null || {
  echo "easy-anti-cheat: $spec/kernel is not signed by the CachyOS EAC CA" >&2
  exit 1
}

put() {
  cmp -s "$1" "$2" || install -m644 "$1" "$2"
}

mkdir -p "$dst" "$ESP/loader/entries"
for loader in "$ESP/EFI/BOOT/BOOTX64.EFI" "$ESP/EFI/systemd/systemd-bootx64.efi"; do
  put "$BOOT_EFI" "$loader"
  sbverify --cert "$CA" "$loader" >/dev/null
done
put "$spec/kernel" "$dst/vmlinuz"
put "$spec/initrd" "$dst/initrd"
sbverify --cert "$CA" "$dst/vmlinuz" >/dev/null

entry=$(mktemp)
trap 'rm -f "$entry"' EXIT
printf 'title   %s\nsort-key zz-eac\nlinux   /EFI/cachyos-eac/vmlinuz\ninitrd  /EFI/cachyos-eac/initrd\noptions init=%s/init %s\n' \
  "$TITLE" "$spec" "$(cat "$spec/kernel-params")" >"$entry"
put "$entry" "$ESP/loader/entries/$ENTRY"

default=/sys/firmware/efi/efivars/LoaderEntryDefault-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
[ "$(tail -c +5 "$default" 2>/dev/null | tr -d '\0')" = "$ENTRY" ] || bootctl set-default "$ENTRY"
