get_mem() {
  local temp_info="$Font_Cyan$Font_B${sinfo[mem]}$Font_Suffix"
  ((ibar_step += 15))
  show_progress_bar "$temp_info" $((55 - ${sinfo[lmem]})) &
  bar_pid="$!" && disown "$bar_pid"
  trap "kill_progress_bar" RETURN
  local idx=0
  local total_mb=0
  meminfo[count]=0
  if command -v lscpu >/dev/null 2>&1; then
    ch=$(lscpu 2>/dev/null | awk -F: '
        tolower($1) ~ /channel/ {
            gsub(/^[ \t]+|[ \t]+$/, "", $2)
            print $2
        }' | head -n1)
    if [[ $ch =~ ^[0-9]+$ ]]; then
      meminfo[mem_channels]="$ch"
    fi
  fi
  if command -v dmidecode >/dev/null 2>&1 && [[ $EUID -eq 0 ]] && [[ ${osinfo[virt]} == "physical-machine" ]]; then
    while IFS= read -r line; do
      case "$line" in
        "Memory Device")
          cur="mem$idx"
          ((idx++))
          ;;
        *"Size:"*)
          if
            [[ $line =~ ^[[:space:]]*Size:[[:space:]]+([0-9]+)[[:space:]]+(MB|GB)$ ]]
          then
            size="${BASH_REMATCH[1]}"
            unit="${BASH_REMATCH[2]}"
            [[ $size == "No" || $size == "None" ]] && continue
            meminfo[$cur.size]="$size$unit"
            [[ $unit == "MB" ]] && ((total_mb += size))
            [[ $unit == "GB" ]] && ((total_mb += size * 1024))
          fi
          ;;
        *"Bank Locator:"*)
          val="${line#*: }"
          val="${val#"${val%%[![:space:]]*}"}"
          val="${val%"${val##*[![:space:]]}"}"
          val="$(echo "$val" | tr 'a-z' 'A-Z')"
          val="$(echo "$val" | sed -E '
                            s/CPU/p/g;
                            s/NODE/n/g;
                            s/CHANNEL/ch/g;
                            s/DIMM/d/g
                        ')"
          val="$(echo "$val" | sed -E 's/^[[:space:]]*P([^A-Z])/p\1/')"
          val="$(echo "$val" | sed -E 's/\b([A-Z])([A-Z]+)\b/\L\1/g')"
          val="$(echo "$val" | sed -E 's/[ _-]//g')"
          meminfo[$cur.slot]="$val"
          ch="${val%%d*}"
          if [[ -n $ch ]]; then
            if [[ -z ${meminfo[mem_channels]} ]]; then
              if [[ -z ${meminfo[_channels_seen]} ]]; then
                meminfo[_channels_seen]="$ch"
              else
                meminfo[_channels_seen]="${meminfo[_channels_seen]} $ch"
              fi
            fi
          fi
          ;;
        *"Type:"*)
          val="${line#*: }"
          val="${val#"${val%%[![:space:]]*}"}"
          val="${val%"${val##*[![:space:]]}"}"
          meminfo[$cur.type]="$val"
          ;;
        *"Manufacturer:"*)
          val="${line#*: }"
          val="${val#"${val%%[![:space:]]*}"}"
          val="${val%"${val##*[![:space:]]}"}"
          meminfo[$cur.vendor]="$val"
          ;;
        *"Serial Number:"*)
          val="${line#*: }"
          val="${val#"${val%%[![:space:]]*}"}"
          val="${val%"${val##*[![:space:]]}"}"
          meminfo[$cur.serial]="$val"
          ;;
        *"Part Number:"*)
          val="${line#*: }"
          val="${val#"${val%%[![:space:]]*}"}"
          val="${val%"${val##*[![:space:]]}"}"
          meminfo[$cur.part]="$val"
          ;;
        *"Configured Memory Speed:"*)
          :
          ;;
        *"Speed:"*)
          val="${line#*: }"
          val="${val#"${val%%[![:space:]]*}"}"
          val="${val%"${val##*[![:space:]]}"}"
          meminfo[$cur.speed]="$(echo "$val" | grep -oE '[0-9]+' | head -n1)"
          ;;
      esac
    done < <(dmidecode -t memory 2>/dev/null)
    meminfo[count]="$idx"
  fi
  if [[ -z ${meminfo[mem_channels]} && -n ${meminfo[_channels_seen]} ]]; then
    meminfo[mem_channels]=$(echo "${meminfo[_channels_seen]}" | tr ' ' '\n' | sort -u | wc -l)
  fi
  if [[ -r /proc/meminfo ]]; then
    while read -r key val _; do
      case "$key" in
        MemTotal:) meminfo[mem_total_kb]="$val" ;;
        MemAvailable:) meminfo[mem_avail_kb]="$val" ;;
        SwapTotal:) meminfo[swap_total_kb]="$val" ;;
        SwapFree:) meminfo[swap_avail_kb]="$val" ;;
      esac
    done </proc/meminfo
    meminfo[mem_used_kb]=$((meminfo[mem_total_kb] - meminfo[mem_avail_kb]))
    meminfo[total]=$(awk -v t="${meminfo[mem_total_kb]}" '
            BEGIN {
                if (t < 1024*1024)
                    printf "%.0f MB", t/1024
                else
                    printf "%.1f GB", t/1024/1024
            }')
    meminfo[used]=$(awk -v u="${meminfo[mem_used_kb]}" -v t="${meminfo[mem_total_kb]}" '
            BEGIN {
                if (t < 1024*1024)
                    printf "%.0f MB", u/1024
                else
                    printf "%.1f GB", u/1024/1024
            }')
    meminfo[avail]=$(awk -v a="${meminfo[mem_avail_kb]}" -v t="${meminfo[mem_total_kb]}" '
            BEGIN {
                if (t < 1024*1024)
                    printf "%.0f MB", a/1024
                else
                    printf "%.1f GB", a/1024/1024
            }')
    if ((meminfo[mem_total_kb] > 0)); then
      meminfo[mem_used_pct]=$(awk -v u="${meminfo[mem_used_kb]}" -v t="${meminfo[mem_total_kb]}" 'BEGIN{printf "%.0f", u*100/t}')
      meminfo[mem_avail_pct]=$((100 - meminfo[mem_used_pct]))
    fi
    if ((meminfo[swap_total_kb] > 0)); then
      meminfo[swap_used_kb]=$((meminfo[swap_total_kb] - meminfo[swap_avail_kb]))
      meminfo[swap_total]=$(awk -v t="${meminfo[swap_total_kb]}" '
                BEGIN {
                    if (t < 1024*1024)
                        printf "%.0f MB", t/1024
                    else
                        printf "%.1f GB", t/1024/1024
                }')
      meminfo[swap_used]=$(awk -v u="${meminfo[swap_used_kb]}" -v t="${meminfo[swap_total_kb]}" '
                BEGIN {
                    if (t < 1024*1024)
                        printf "%.0f MB", u/1024
                    else
                        printf "%.1f GB", u/1024/1024
                }')
      meminfo[swap_avail]=$(awk -v a="${meminfo[swap_avail_kb]}" -v t="${meminfo[swap_total_kb]}" '
                BEGIN {
                    if (t < 1024*1024)
                        printf "%.0f MB", a/1024
                    else
                        printf "%.1f GB", a/1024/1024
                }')
    fi
  fi
  if ((meminfo[swap_total_kb] > 0)); then
    meminfo[swap_used_pct]=$(awk -v u="${meminfo[swap_used_kb]}" -v t="${meminfo[swap_total_kb]}" 'BEGIN{printf "%.0f", u*100/t}')
    meminfo[swap_avail_pct]=$((100 - meminfo[swap_used_pct]))
  fi
  if [[ -z ${meminfo[balloon]} && -z ${meminfo[neighbor]} ]]; then
    case "${osinfo[virt]}" in
      kvm)
        if
          lsmod 2>/dev/null | grep -q '^virtio_balloon'
        then
          meminfo[balloon]=1
        else
          meminfo[balloon]=0
        fi
        if [[ -r /sys/kernel/mm/ksm/run ]] && [[ "$(cat /sys/kernel/mm/ksm/run)" == "1" ]]; then
          meminfo[ksm]=1
        else
          meminfo[ksm]=0
        fi
        ;;
      lxc) meminfo[neighbor]=$(ls /sys/devices/virtual/block 2>/dev/null | grep -c '^dm') ;;
    esac
  fi
}
test_mem() {
  local temp_info="$Font_Cyan$Font_B${sinfo[membench]}$Font_Suffix"
  ((ibar_step += 5))
  show_progress_bar "$temp_info" $((55 - ${sinfo[lmembench]})) &
  bar_pid="$!" && disown "$bar_pid"
  trap "kill_progress_bar" RETURN
  command -v sysbench >/dev/null 2>&1 || return
  local r_mib w_mib out
  out="$(sysbench memory \
    --memory-block-size=1M \
    --memory-total-size=1000G \
    --memory-oper=write \
    --memory-access-mode=seq \
    --time=5 run 2>/dev/null)"
  w_mib="$(awk -F'[()]' '/MiB\/sec/ {print $2}' <<<"$out" | awk '{print $1}')"
  if [[ -z $w_mib ]]; then
    out="$(sysbench --test=memory \
      --memory-block-size=1M \
      --memory-total-size=1000G \
      --memory-oper=write \
      --memory-access-mode=seq \
      run 2>/dev/null)"
    w_mib="$(awk -F'[()]' '/MiB\/sec/ {print $2}' <<<"$out" | awk '{print $1}')"
  fi
  out="$(sysbench memory \
    --memory-block-size=1M \
    --memory-total-size=1000G \
    --memory-oper=read \
    --memory-access-mode=seq \
    --time=5 run 2>/dev/null)"
  r_mib="$(awk -F'[()]' '/MiB\/sec/ {print $2}' <<<"$out" | awk '{print $1}')"
  if [[ -z $r_mib ]]; then
    out="$(sysbench --test=memory \
      --memory-block-size=1M \
      --memory-total-size=1000G \
      --memory-oper=read \
      --memory-access-mode=seq \
      run 2>/dev/null)"
    r_mib="$(awk -F'[()]' '/MiB\/sec/ {print $2}' <<<"$out" | awk '{print $1}')"
  fi
  [[ -n $w_mib ]] && meminfo[write]=$(awk -v v="$w_mib" 'BEGIN{printf "%.1f", v*1.048576}')
  [[ -n $r_mib ]] && meminfo[read]=$(awk -v v="$r_mib" 'BEGIN{printf "%.1f", v*1.048576}')
  local avg_lat_ns
  out="$(sysbench memory \
    --memory-block-size=64 \
    --memory-total-size=1000G \
    --memory-oper=read \
    --memory-access-mode=rnd \
    --time=5 run 2>/dev/null)"
  avg_lat_ns="$(awk '
        /total time:/   { t=$3 }
        /total number of events:/ { n=$5 }
        END {
            if (t>0 && n>0)
                printf "%.0f", (t/n)*1e9
        }' <<<"$out")"
  if [[ -z $avg_lat_ns ]]; then
    out="$(sysbench --test=memory \
      --memory-block-size=64 \
      --memory-total-size=1000G \
      --memory-oper=read \
      --memory-access-mode=rnd \
      run 2>/dev/null)"
    avg_lat_ns="$(awk '
            /avg:/ {
                gsub(/[^0-9.]/,"",$2)
                printf "%.0f", $2*1000
            }' <<<"$out")"
  fi
  [[ -n $avg_lat_ns ]] && meminfo[lat]="$avg_lat_ns"
}
