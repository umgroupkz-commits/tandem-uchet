#!/bin/bash
# Задание «Тандем запасной сервер» на Acer: поднять программу и держать Linux включённым, пока задание не остановят.
W=/mnt/c/tandem-rezerv
rezhim=$(tr -d '\r\n' < "$W/rezhim.txt" 2>/dev/null)
{ if [ "$rezhim" = prodolzhit ]; then bash "$W/razvernut.sh" --prodolzhit; else bash "$W/razvernut.sh"; fi || echo "ошибка: код $?"; } > "$W/razvernut.log" 2>&1
exec sleep infinity
