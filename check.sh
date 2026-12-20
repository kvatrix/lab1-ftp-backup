#!/usr/bin/env bash
# На клиенте стенда. Сравнить восстановленный каталог с исходным.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
dir=/srv/lab/demo
for target in '192.168.77.0/29' '192.168.77.0/255.255.255.248'; do
    result=$(bash ./backup.sh "$dir" "$target")
    echo "$result"
    file=${result##*/}
    curl --disable -fsS --noproxy '*' --netrc-file /etc/lab-backup.netrc \
        --ftp-skip-pasv-ip --max-time 120 "ftp://192.168.77.2/incoming/$file" -o "$tmp/copy.tar.gz"
    dest=$(mktemp -d "$tmp/restore.XXXXXX")
    tar -xzf "$tmp/copy.tar.gz" -C "$dest"
    diff -r -- "$dir" "$dest/demo"
    echo "Восстановлено без отличий: $target"
done

reject() {
    if bash ./backup.sh "$@"; then
        echo "Неожиданный успех: $*" >&2
        exit 1
    fi
}
reject . 192.168.77.0/29
reject /etc/hosts 192.168.77.0/29
reject "$dir" 192.168.77.256/29
reject "$dir" 192.168.77.1/33
reject "$dir" 192.168.77.1 255.0.255.0
reject "$dir" 192.168.77.7/32
reject "$dir" 192.168.77.1/32
echo "Проверки ошибок пройдены"
