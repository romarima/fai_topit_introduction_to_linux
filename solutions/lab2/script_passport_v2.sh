#!/usr/bin/env bash

for app in lspci dmidecode lshw; do
	if ! which "$app" >/dev/null 2>&1; then
		echo "'$app' не установлено"
		exit 1
	fi
done

mkdir -p PASSPORT/log PASSPORT/tmp

# Сбор данных
# =======================================

date > PASSPORT/tmp/host.tmp
hostname >> PASSPORT/tmp/host.tmp

whoami > PASSPORT/tmp/user.tmp
who >> PASSPORT/tmp/user.tmp

pwd > PASSPORT/tmp/files.tmp
ls -l >> PASSPORT/tmp/files.tmp

# ядро
uname -s -r -m > PASSPORT/tmp/kernel_raw.tmp
# операционная система
cat /etc/os-release > PASSPORT/tmp/os_raw.tmp
# процессор
lscpu > PASSPORT/tmp/cpu_raw.tmp
# память
free -h > PASSPORT/tmp/memory_raw.tmp
# материнская плата
dmidecode -t baseboard > PASSPORT/tmp/baseboard_raw.tmp
# биос
dmidecode -t bios > PASSPORT/tmp/bios_raw.tmp
# Устройства PCI
lspci > PASSPORT/tmp/pci_raw.tmp

# Обработка данных
# ======================================

# процессор
LC_ALL=C grep "Model name:" PASSPORT/tmp/cpu_raw.tmp > PASSPORT/tmp/cpu.tmp
grep -m 1 "cpu MHz" /proc/cpuinfo >> PASSPORT/tmp/cpu.tmp 
LC_ALL=C grep "CPU(s):" PASSPORT/tmp/cpu_raw.tmp >> PASSPORT/tmp/cpu.tmp
LC_ALL=C grep "cache:" PASSPORT/tmp/cpu_raw.tmp >> PASSPORT/tmp/cpu.tmp

# ОС
grep "VERSION=" PASSPORT/tmp/os_raw.tmp > PASSPORT/tmp/os.tmp

# память
grep "Mem:" PASSPORT/tmp/memory_raw.tmp > PASSPORT/tmp/memory.tmp

# материнская плата
grep "Product Name:" PASSPORT/tmp/baseboard_raw.tmp > PASSPORT/tmp/baseboard.tmp
grep "Manufacturer:" PASSPORT/tmp/baseboard_raw.tmp >> PASSPORT/tmp/baseboard.tmp

# БИОС
grep "Version:" PASSPORT/tmp/bios_raw.tmp > PASSPORT/tmp/bios.tmp
grep "Release Date:" PASSPORT/tmp/bios_raw.tmp >> PASSPORT/tmp/bios.tmp

{
echo "=== Host information ==="
cat PASSPORT/tmp/host.tmp
echo ""

echo "=== User information ==="
cat PASSPORT/tmp/user.tmp
echo ""

echo "=== Files information ==="
cat PASSPORT/tmp/files.tmp
echo ""

echo "=== Kernel info ==="
cat PASSPORT/tmp/kernel_raw.tmp
echo ""

echo "=== OS info ==="
cat PASSPORT/tmp/os.tmp
echo ""

echo "=== CPU info ==="
cat PASSPORT/tmp/cpu.tmp
echo ""

echo "=== Memory info ==="
cat PASSPORT/tmp/memory.tmp
echo ""

echo "=== Baseboard info ==="
cat PASSPORT/tmp/baseboard.tmp
echo ""

echo "=== BIOS info ==="
cat PASSPORT/tmp/bios.tmp
echo ""

echo "=== PCI info ==="
cat PASSPORT/tmp/pci_raw.tmp
echo ""

} > PASSPORT/passport.txt

echo "Script was started $(date)" >> PASSPORT/log/report.log
find PASSPORT -type f -name "*.tmp" -delete
