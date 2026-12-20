#!/usr/bin/env bash
set -euo pipefail
umask 077
export PATH=/usr/bin:/bin
die() { echo "Ошибка: $*" >&2; exit 1; }

# Представляем IPv4 одним 32-битным числом для побитовых операций.
ipv4() {
    local octet value=0
    local -a parts
    [[ $1 =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || die "некорректный IPv4: $1"
    IFS=. read -r -a parts <<< "$1"
    for octet in "${parts[@]}"; do
        (( 10#$octet <= 255 )) || die "октет вне диапазона: $octet"
        value=$(( (value << 8) | 10#$octet ))
    done
    echo "$value"
}

if [[ $# == 2 && $2 == */* ]]; then
    ip=${2%/*}
    mask=${2##*/}
elif [[ $# == 3 ]]; then
    ip=$2
    mask=$3
else
    die "backup.sh /путь/к/каталогу IP/префикс или backup.sh /путь/к/каталогу IP маска"
fi
[[ $1 == /* && -d $1 ]] || die "нужен абсолютный путь к каталогу"
dir=$(realpath -e -- "$1")
[[ $dir != / ]] || die "архивирование корня запрещено"
addr=$(ipv4 "$ip")
if [[ $mask =~ ^[0-9]{1,2}$ ]]; then
    (( 10#$mask <= 32 )) || die "префикс должен быть от 0 до 32"
    bits=$(( (0xffffffff << (32 - 10#$mask)) & 0xffffffff ))
else
    bits=$(ipv4 "$mask")
fi
hostmask=$((0xffffffff ^ bits))
(( (hostmask & (hostmask + 1)) == 0 )) || die "разрыв в маске"
first=$((addr & bits))
last=$((first | hostmask))
# В /31 и /32 используем все адреса.
if (( hostmask > 1 )); then
    first=$((first + 1))
    last=$((last - 1))
fi

# Разрешены только два узла изолированной сети стенда, по возрастанию.
destinations=()
for host in 192.168.77.1 192.168.77.2; do
    n=$(ipv4 "$host")
    if (( n >= first && n <= last )); then destinations+=("$host"); fi
done
(( ${#destinations[@]} )) || die "в подсети нет узлов стенда"
netrc=${BACKUP_NETRC:-/etc/lab-backup.netrc}
[[ -r $netrc ]] || die "нет доступа к $netrc"

tmp=$(mktemp -d /var/tmp/lab-backup.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
[[ $tmp != "$dir"/* ]] || die "временный файл оказался внутри исходного каталога"
file="backup-$(date -u +%Y%m%dT%H%M%SZ)-${tmp##*.}.tar.gz"
tar -czf "$tmp/$file" -C "$(dirname -- "$dir")" -- "$(basename -- "$dir")"
for host in "${destinations[@]}"; do
    echo "FTP: $host"
    if curl --disable --silent --show-error --fail --noproxy '*' \
        --connect-timeout 3 --max-time 120 --ftp-skip-pasv-ip \
        --netrc-file "$netrc" --upload-file "$tmp/$file" \
        --quote "-RNFR $file.part" --quote "-RNTO $file" \
        "ftp://$host/incoming/$file.part"; then
        echo "Загружено: $host/incoming/$file"
        exit 0
    fi
done
die "ни один узел стенда не принял архив"
