#!/usr/bin/env bash
# Prints "cpu% mem% memUsedGB memTotalGB tempC" every 2 seconds for the shell's system monitor.
temp_file=""
for h in /sys/class/hwmon/hwmon*; do
  [[ $(cat "$h/name" 2>/dev/null) == k10temp || $(cat "$h/name" 2>/dev/null) == coretemp ]] && { temp_file="$h/temp1_input"; break; }
done
read -r _ a b c d e f g h _ < /proc/stat; pt=$((a+b+c+d+e+f+g+h)); pi=$((d+e))
delay=0.3   # the first reading comes quickly, since this only runs while the System tab is open
while sleep $delay; do
  delay=2
  read -r _ a b c d e f g h _ < /proc/stat; t=$((a+b+c+d+e+f+g+h)); i=$((d+e))
  dt=$((t-pt)); cpu=$(( dt > 0 ? (100*(dt-(i-pi)))/dt : 0 )); pt=$t; pi=$i
  while read -r k v _; do case $k in MemTotal:) mt=$v;; MemAvailable:) ma=$v;; esac; done < /proc/meminfo
  mu=$((mt-ma))
  temp=0; [[ -n $temp_file ]] && temp=$(( $(cat "$temp_file") / 1000 ))
  printf '%d %d %d.%d %d.%d %d\n' "$cpu" $((100*mu/mt)) $((mu/1048576)) $(( (mu%1048576)*10/1048576 )) $((mt/1048576)) $(( (mt%1048576)*10/1048576 )) "$temp"
done
