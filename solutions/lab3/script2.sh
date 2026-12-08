#!/usr/bin/env bash

if [[ "$EUID" -ne 0 ]]; then
    echo "Скрипт запущен не от root"
    exit 1  
fi

if [[ "$#" -ne 2 ]]; then
    echo "$0 количество начальный_номер"
    exit 1
fi 

count="$1"
start="$2"

if ! (( count > 0 && start >= 0 )) 2>/dev/null; then
    echo "Параметры должны быть целыми положительными числами" >&2
    exit 1
fi

end=$((start + count - 1))

for (( i=start; i<=end; i++ )); do
    user="u${i}"
    pass="DerParol${i}"

    if id "$user" &>/dev/null; then
        echo "Пользователь $user уже существует"
        continue
    fi

    useradd -m -s /bin/bash "$user"
    echo "${user}:${pass}" | chpasswd
    echo "Создан пользователь: $userame"
done