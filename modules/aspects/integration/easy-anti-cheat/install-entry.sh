toplevel=$1
spec=$(readlink -f "$toplevel/specialisation/$SPECIALISATION")
dst="$ESP/EFI/cachyos-eac"
label="CachyOS EAC"

sbverify --cert "$CA" "$spec/kernel" >/dev/null || {
  echo "easy-anti-cheat: $spec/kernel is not signed by the CachyOS EAC CA" >&2
  exit 1
}

put() {
  cmp -s "$1" "$2" || install -m644 "$1" "$2"
}

mkdir -p "$dst" "$ESP/loader/entries"
put "$BOOT_EFI" "$dst/systemd-bootx64.efi"
put "$spec/kernel" "$dst/vmlinuz"
put "$spec/initrd" "$dst/initrd"
sbverify --cert "$CA" "$dst/vmlinuz" >/dev/null
sbverify --cert "$CA" "$dst/systemd-bootx64.efi" >/dev/null

entry=$(mktemp)
trap 'rm -f "$entry"' EXIT
printf 'title   %s\nsort-key zz-eac\nlinux   /EFI/cachyos-eac/vmlinuz\ninitrd  /EFI/cachyos-eac/initrd\noptions init=%s/init %s\n' \
  "$TITLE" "$spec" "$(cat "$spec/kernel-params")" >"$entry"
put "$entry" "$ESP/loader/entries/$ENTRY"

efibootmgr | grep -qF "$label" || {
  dev=$(findmnt -no SOURCE "$ESP")
  efibootmgr --quiet --create-only \
    --disk "/dev/$(lsblk -no PKNAME "$dev")" \
    --part "$(cat "/sys/class/block/$(basename "$dev")/partition")" \
    --label "$label" \
    --loader '\EFI\cachyos-eac\systemd-bootx64.efi'
}

num=$(efibootmgr | sed -n "s/^Boot\([0-9A-Fa-f]\{4\}\)\*\{0,1\} $label\b.*/\1/p" | head -n1)
order=$(efibootmgr | sed -n 's/^BootOrder: //p')
case ",$order," in
  ",$num,"*) ;;
  *) efibootmgr --quiet --bootorder "$num${order:+,}$(tr , '\n' <<<"$order" | grep -vx "$num" | paste -sd,)" ;;
esac

default=/sys/firmware/efi/efivars/LoaderEntryDefault-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
[ "$(tail -c +5 "$default" 2>/dev/null | tr -d '\0')" = "$ENTRY" ] || bootctl set-default "$ENTRY"
