#!/usr/bin/env bash

REPORT="PASSPORT/inventory.txt"
LOG="PASSPORT/log/report.log"
TMP="PASSPORT/tmp"
SUDO=""
DESC=""
IS_LASTLOG2=0
IS_SSHD=0
IS_LVM=0
IS_DOCKER=0

usage() {
	cat <<EOF
$0 [-h] [Файл_отчета]
-h Вывести справку
Файл_отчета Путь к файлу отчета (default: PASSPORT/INVENTORY.txt)
EOF
}

cleanup() {
	if [[ -d "$TMP" ]]; then
		find "$TMP" -type f -name "*.tmp" -delete 2>/dev/null
	fi
}

die() {
	echo "error - $*" >&2
	exit 1
}

check_privileges() {
	if [[ "$EUID" -eq 0 ]]; then
		SUDO=""
		DESC="Запущено от root"
	elif command -v sudo >/dev/null 2>&1 && (sudo -n true 2>/dev/null || sudo -v 2>/dev/null); then
		SUDO="sudo"
		DESC="$(whoami) запустил через sudo"
	else
		die "Недостаточно прав"
	fi
}

check_tools() {
	local tool="$1"
	local pkg="${2:-$1}"
	local mode="${3:-required}"
	if ! command -v "$tool" >/dev/null 2>&1; then
		if [[ "$mode" == "required" ]]; then
			die "'$tool' не установлена"
		else
			echo "Предупреждение: '$tool' не установлена"
			return 1
		fi
	fi
	return 0
}
write_part() {
	local title="$1"
	local src="$2"
	{
		echo "===== $title ====="
		if [[ -s "$src" ]]; then
			cat "$src"
		else
			echo "Нет данных"
		fi
		echo ""
	} >> "$REPORT"
}

log_run() {
	echo "Script was started $(date), v5, report='$REPORT', '$DESC'" >> "$LOG"
}


if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
	usage
	exit 0
fi

if [[ -n "${1:-}" ]]; then
	REPORT="$1"
fi


trap cleanup EXIT INT TERM

check_privileges

check_tools lspci pciutils required
check_tools dmidecode dmidecode required
check_tools lshw lshw required
check_tools lastlog2 lastlog2 optional && IS_LASTLOG2=1
check_tools sshd openssh-server optional && IS_SSHD=1
check_tools lsblk util-linux required
check_tools blockdev util-linux required
check_tools blkid util-linux required
check_tools findmnt util-linux required
check_tools df coreutils required

if check_tools pvs lvm2 optional && check_tools vgs lvm2 optional && check_tools lvs lvm2 optional; then
	IS_LVM=1
fi

if check_tools docker docker-ce optional; then
	IS_DOCKER=1
fi

mkdir -p "$(dirname "$REPORT")" "$(dirname "$LOG")" "$TMP"

# Сбор данных
# =======================================

date > "$TMP/host.tmp"
hostname >> "$TMP/host.tmp"

whoami > "$TMP/user.tmp"
who >> "$TMP/user.tmp"

pwd > "$TMP/files.tmp"
ls -l >> "$TMP/files.tmp"

# ядро
uname -s -r -m > "$TMP/kernel_raw.tmp"
# операционная система
cat /etc/os-release > "$TMP/os_raw.tmp"

# процессор
lscpu > "$TMP/cpu_raw.tmp"
# память
free -h > "$TMP/memory_raw.tmp"

# материнская плата
$SUDO dmidecode -t baseboard > "$TMP/baseboard_raw.tmp" 2>/dev/null
# биос
$SUDO dmidecode -t bios > "$TMP/bios_raw.tmp" 2>/dev/null

# Устройства PCI
lspci > "$TMP/pci_raw.tmp"

getent passwd > "$TMP/passwd_raw.tmp"

$SUDO cat /etc/shadow > "$TMP/shadow_raw.tmp" 2>/dev/null

if [[ "$IS_SSHD" -eq 1 ]]; then
	$SUDO sshd -T > "$TMP/sshd_raw.tmp" 2>/dev/null
else
	: > "$TMP/sshd_raw.tmp"
fi

ps -eo pid,ppid,user,%mem,cmd --sort=-%mem > "$TMP/ps_raw.tmp"

find /usr/bin /usr/sbin -type f -perm -4000 2>/dev/null | sort > "$TMP/suid.tmp"

# Диски
LC_ALL=C lsblk -dn -e7 -P -o NAME,SIZE,MODEL > "$TMP/disks_raw.tmp" 2>/dev/null

# Разделы
LC_ALL=C lsblk -n -e7 -P -o NAME,PKNAME,SIZE,PTTYPE,PARTUUID,TYPE > "$TMP/parts_raw.tmp" 2>/dev/null

# Файловые системы и df
LC_ALL=C lsblk -n -e7 -P -o PATH,FSTYPE,UUID,LABEL,SIZE,TYPE > "$TMP/fs_raw.tmp" 2>/dev/null
LC_ALL=C df -hT -P 2>/dev/null | tail -n +2 > "$TMP/df_raw.tmp"

# Смонтированные дисковые ФС
LC_ALL=C findmnt -rn -t ext2,ext3,ext4,xfs,btrfs,vfat,ntfs,ntfs3,exfat \
	-o SOURCE,TARGET,FSTYPE,OPTIONS > "$TMP/mounts_raw.tmp" 2>/dev/null

# LVM
if [[ "$IS_LVM" -eq 1 ]]; then
	$SUDO LC_ALL=C pvs --noheadings --separator '|' -o pv_name,vg_name,pv_size,pv_free > "$TMP/pvs_raw.tmp" 2>/dev/null
	$SUDO LC_ALL=C vgs --noheadings --separator '|' -o vg_name,pv_count,lv_count,vg_size,vg_free > "$TMP/vgs_raw.tmp" 2>/dev/null
	$SUDO LC_ALL=C lvs -a --noheadings --separator '|' -o lv_name,vg_name,lv_size,segtype,devices > "$TMP/lvs_raw.tmp" 2>/dev/null
else
	: > "$TMP/pvs_raw.tmp"
	: > "$TMP/vgs_raw.tmp"
	: > "$TMP/lvs_raw.tmp"
fi

# DOCKER
if [[ "$IS_DOCKER" -eq 1 ]] && systemctl is-active --quiet docker; then
	DOCKER_ACTIVE=1
	$SUDO docker version --format '{{.Client.Version}}' > "$TMP/docker_client_raw.tmp" 2>/dev/null
	$SUDO docker version --format '{{.Server.Version}}' > "$TMP/docker_server_raw.tmp" 2>/dev/null
	$SUDO docker images --format '{{.Repository}}\t{{.Tag}}\t{{.ID}}\t{{.Size}}' > "$TMP/docker_images_raw.tmp" 2>/dev/null
	$SUDO docker ps --format '{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}' > "$TMP/docker_ps_raw.tmp" 2>/dev/null
else
	DOCKER_ACTIVE=0
	: > "$TMP/docker_client_raw.tmp"
	: > "$TMP/docker_server_raw.tmp"
	: > "$TMP/docker_images_raw.tmp"
	: > "$TMP/docker_ps_raw.tmp"
fi

# Обработка данных
# ======================================

# процессор
LC_ALL=C grep "Model name:" "$TMP/cpu_raw.tmp" > "$TMP/cpu.tmp"
grep -m 1 "cpu MHz" /proc/cpuinfo >> "$TMP/cpu.tmp" 
LC_ALL=C grep "CPU(s):" "$TMP/cpu_raw.tmp" >> "$TMP/cpu.tmp"
LC_ALL=C grep "cache:" "$TMP/cpu_raw.tmp" >> "$TMP/cpu.tmp"

# ОС
grep "VERSION=" "$TMP/os_raw.tmp" > "$TMP/os.tmp"

# память
grep "Mem:" "$TMP/memory_raw.tmp" > "$TMP/memory.tmp"

# материнская плата
grep "Product Name:" "$TMP/baseboard_raw.tmp" > "$TMP/baseboard.tmp"
grep "Manufacturer:" "$TMP/baseboard_raw.tmp" >> "$TMP/baseboard.tmp"

# БИОС
grep "Version:" "$TMP/bios_raw.tmp" > "$TMP/bios.tmp"
grep "Release Date:" "$TMP/bios_raw.tmp" >> "$TMP/bios.tmp"


{
	for uname in $(awk -F: '$3 == 0 || ($3 >= 1000 && $3 < 65534) {print $1}' "$TMP/passwd_raw.tmp"); do
	uid=$(id -u "$uname")
	group_list=$(id -nG "$uname")

	if [[ "$IS_LASTLOG2" -eq 1 ]]; then
		last_in=$(lastlog2 -u "$uname" 2>/dev/null | tail -n 1)
		if [[ -z "$last_in" || "$last_in" == *"Never logged in"* || "$last_in" == Username* ]]; then
			last_in="Нет данных"
		fi
	else
		last_in="Нет данных"
	fi
	
	pass_chg=$($SUDO LC_ALL=C chage -l "$uname" 2>/dev/null | grep "Last password change" | cut -d: -f2)
	echo "Пользователь; $uname | UID: $uid | Группы: $group_list | Вход: $last_in | Смена пароля: ${pass_chg:- Нет данных}"
	done
} > "$TMP/users.tmp"


{
	if [[ -s "$TMP/sshd_raw.tmp" ]]; then
		for param in permitrootlogin port logingracetime maxauthtries passwordauthentication pubkeyauthentication; do
			val=$(grep -w "^$param" "$TMP/sshd_raw.tmp" | cut -d' ' -f2)
			if grep -Riq "^$param " /etc/ssh/sshd_config /etc/ssh/sshd_config.d/ 2>/dev/null; then
				note="Задан в конфиге"
			else
				note="По умолчанию"
			fi

			echo "$param = $val ($note)"
		done
	else
		echo "Нет данных"
	fi
} > "$TMP/sshd.tmp"

head -n 6 "$TMP/ps_raw.tmp" > "$TMP/top5.tmp"

{
	empty_pass=$(awk -F: '$2 == "" {print $1}' "$TMP/shadow_raw.tmp")
	extra_root=$(awk -F: '$3 == 0 && $1 != "root" {print $1}' "$TMP/passwd_raw.tmp")
	echo "Пустой пароль: ${empty_pass:-нет}"
	echo "Лишние аккаунты с UID 0: ${extra_root:-нет}"
} > "$TMP/suspicious.tmp"

{
	printf "%-14s %-10s %-12s %-14s %s\n" "ИМЯ" "ОБЪЁМ" "СЕКТОР(Б)" "СЕКТОРОВ" "МОДЕЛЬ"
	while IFS= read -r line; do
		[[ -z "$line" ]] && continue
		NAME=""; SIZE=""; MODEL=""
		eval "$line"
		dev="/dev/${NAME}"
		ss="$($SUDO LC_ALL=C blockdev --getss "$dev" 2>/dev/null || echo "—")"
		sz="$($SUDO LC_ALL=C blockdev --getsz "$dev" 2>/dev/null || echo "—")"
		printf "%-14s %-10s %-12s %-14s %s\n" "$dev" "${SIZE:-—}" "${ss:-—}" "${sz:-—}" "${MODEL:-—}"
	done < "$TMP/disks_raw.tmp"
} > "$TMP/disks.tmp"

{
	printf "%-14s %-12s %-10s %-10s %s\n" "РАЗДЕЛ" "ДИСК" "РАЗМЕР" "ТАБЛИЦА" "PARTUUID"
	part_count=0
	while IFS= read -r line; do
		[[ -z "$line" ]] && continue
		NAME=""; PKNAME=""; SIZE=""; PTTYPE=""; PARTUUID=""; TYPE=""
		eval "$line"
		[[ "$TYPE" != "part" ]] && continue
		part_count=$((part_count + 1))
		printf "%-14s %-12s %-10s %-10s %s\n" \
			"/dev/${NAME}" "${PKNAME:+/dev/${PKNAME}}" "${SIZE:-—}" "${PTTYPE:-—}" "${PARTUUID:-—}"
	done < "$TMP/parts_raw.tmp"
	if [[ "$part_count" -eq 0 ]]; then
		echo "Разделы не обнаружены"
	fi
} > "$TMP/parts.tmp"

{
	printf "%-28s %-12s %-38s %-12s %-8s %-8s %s\n" "УСТРОЙСТВО" "ТИП" "UUID" "МЕТКА" "РАЗМЕР" "ЗАНЯТО" "ИСП.%"
	while IFS= read -r line; do
		[[ -z "$line" ]] && continue
		DEV_PATH=""; FSTYPE=""; UUID=""; LABEL=""; SIZE=""; TYPE=""
		eval "${line/PATH=/DEV_PATH=}"
		if [[ "$TYPE" == "disk" && -z "$FSTYPE" ]]; then
			continue
		fi
		used="—"; usep="—"; df_size="${SIZE:-—}"
		real_path="$(readlink -f "$DEV_PATH" 2>/dev/null || echo "$DEV_PATH")"
		df_line="$(awk -v p1="$DEV_PATH" -v p2="$real_path" '$1 == p1 || $1 == p2 {print $3, $4, $6; exit}' "$TMP/df_raw.tmp")"
		if [[ -n "$df_line" ]]; then
			read -r df_size used usep <<< "$df_line"
		fi
		printf "%-28s %-12s %-38s %-12s %-8s %-8s %s\n" \
			"${DEV_PATH:-—}" "${FSTYPE:-—}" "${UUID:-—}" "${LABEL:-—}" "$df_size" "$used" "$usep"
	done < "$TMP/fs_raw.tmp"
} > "$TMP/fs.tmp"

{
	printf "%-28s %-20s %-8s %s\n" "ИСТОЧНИК" "ТОЧКА_МОНТИРОВАНИЯ" "ТИП" "ОПЦИИ"
	while read -r src tgt fst opts; do
		[[ -z "${src:-}" ]] && continue
		printf "%-28s %-20s %-8s %s\n" "$src" "$tgt" "$fst" "$opts"
	done < "$TMP/mounts_raw.tmp"

	echo ""
	echo "--- Сверка с /etc/fstab ---"
	missing_fstab=0
	if [[ -r /etc/fstab ]]; then
		while read -r spec file vfstype mntops rest; do
			[[ -z "${spec:-}" || "$spec" == \#* ]] && continue
			[[ "$vfstype" == "swap" || "$file" == "none" ]] && continue
			if ! LC_ALL=C findmnt -rn --target "$file" >/dev/null 2>&1; then
				echo "НЕ СМОНТИРОВАНО: $spec -> $file ($vfstype, $mntops)"
				missing_fstab=$((missing_fstab + 1))
			fi
		done < /etc/fstab
	fi
	if [[ "$missing_fstab" -eq 0 ]]; then
		echo "Все дисковые записи из /etc/fstab смонтированы."
	fi
} > "$TMP/mounts.tmp"

{
	if [[ "$IS_LVM" -eq 0 ]] || [[ ! -s "$TMP/pvs_raw.tmp" && ! -s "$TMP/vgs_raw.tmp" && ! -s "$TMP/lvs_raw.tmp" ]]; then
		echo "LVM не используется"
	else
		echo "[Физические тома (PV)]"
		printf "%-18s %-14s %-12s %s\n" "PV" "VG" "РАЗМЕР" "СВОБОДНО"
		awk -F'|' '{gsub(/^ +| +$/,"",$1); printf "%-18s %-14s %-12s %s\n", $1, ($2==""?"—":$2), $3, $4}' "$TMP/pvs_raw.tmp"

		echo ""
		echo "[Группы томов (VG)]"
		printf "%-14s %-6s %-6s %-12s %s\n" "VG" "PVs" "LVs" "РАЗМЕР" "СВОБОДНО"
		awk -F'|' '{gsub(/^ +| +$/,"",$1); printf "%-14s %-6s %-6s %-12s %s\n", $1, $2, $3, $4, $5}' "$TMP/vgs_raw.tmp"

		echo ""
		echo "[Логические тома (LV) и устройства]"
		printf "%-24s %-12s %-10s %-10s %s\n" "LV" "VG" "РАЗМЕР" "ТИП" "УСТРОЙСТВА"
		awk -F'|' '{gsub(/^ +| +$/,"",$1); printf "%-24s %-12s %-10s %-10s %s\n", $1, $2, $3, ($4==""?"—":$4), ($5==""?"—":$5)}' "$TMP/lvs_raw.tmp"
	fi
} > "$TMP/lvm.tmp"

{
	if [[ "$IS_DOCKER" -eq 0 ]]; then
		echo "Docker не установлен"
	elif [[ "$DOCKER_ACTIVE" -eq 0 ]]; then
		echo "Docker установлен, служба не запущена"
	else
		c_ver=$(cat "$TMP/docker_client_raw.tmp")
		s_ver=$(cat "$TMP/docker_server_raw.tmp")
		echo "Версия клиента: ${c_ver:--}"
		echo "Версия сервера: ${s_ver:--}"
		echo ""
		echo "Образы"
		if [[ -s "$TMP/docker_image_raw.tmp" ]]; then
			{
				printf "РЕПОЗИТОРИЙ\tТЕГ\tID\tРАРЗМЕР\n"
				cat "$TMP/docker_images_raw.tmp"
			} | column -t -s $'\t'
		else
			echo "Образы не обнаружены"
		fi
		echo ""
		echo "Запущенные контейнеры"
		if [[ -s "$TMP/docker_ps_raw.tmp" ]]; then
			{
				printf "ID\tИМЯ\tОБРАЗ\tСТАТУС\tПОРТЫ\n"
				cat "$TMP/docker_ps_raw.tmp"
			} | column -t -s $'\t'
		else
			echo "Запущенных контейнеров нет"
		fi
	fi
} > "$TMP/docker.tmp"

{
	echo "Отчет инвентаризации"
	echo "Режим - $DESC"
	echo ""
} > "$REPORT"

write_part "Host info" "$TMP/host.tmp"
write_part "User info" "$TMP/user.tmp"
write_part "Files info" "$TMP/files.tmp"
write_part "Kernel info" "$TMP/kernel_raw.tmp"
write_part "OS info" "$TMP/os.tmp"
write_part "CPU info" "$TMP/cpu.tmp"
write_part "Memory info" "$TMP/memory.tmp"
write_part "Baseboard info" "$TMP/baseboard.tmp"
write_part "BIOS info" "$TMP/bios.tmp"
write_part "PCI info" "$TMP/pci_raw.tmp"
write_part "users" "$TMP/users.tmp"
write_part "sshd parameters" "$TMP/sshd.tmp"
write_part "top 5 processes" "$TMP/top5.tmp"
write_part "suspicious users" "$TMP/suspicious.tmp"
write_part "suid files" "$TMP/suid.tmp"
write_part "Диски" "$TMP/disks.tmp"
write_part "Разделы" "$TMP/parts.tmp"
write_part "Файловые системы" "$TMP/fs.tmp"
write_part "Точки монтирования" "$TMP/mounts.tmp"
write_part "LVM" "$TMP/lvm.tmp"
write_part "Docker" "$TMP/docker.tmp"

log_run
echo "Отчет сохранен в $REPORT"
