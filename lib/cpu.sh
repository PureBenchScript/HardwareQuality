get_cgroup_cpu_and_pids() {
  local cpuset quota period pids
  if [[ -r /sys/fs/cgroup/cpuset.cpus ]]; then
    cpuset=$(</sys/fs/cgroup/cpuset.cpus)
  elif [[ -r /sys/fs/cgroup/cpuset/cpuset.cpus ]]; then
    cpuset=$(</sys/fs/cgroup/cpuset/cpuset.cpus)
  fi
  if [[ -n $cpuset ]]; then
    local total=0
    IFS=',' read -ra parts <<<"$cpuset"
    for p in "${parts[@]}"; do
      if [[ $p == *-* ]]; then
        total=$((total + ${p#*-} - ${p%-*} + 1))
      elif [[ -n $p ]]; then
        total=$((total + 1))
      fi
    done
    echo "$total"
  else
    if [[ -r /sys/fs/cgroup/cpu.max ]]; then
      read quota period </sys/fs/cgroup/cpu.max
      [[ $quota != "max" && $period -gt 0 ]] && printf '%.1f\n' "$(awk "BEGIN{print $quota/$period}")"
    elif [[ -r /sys/fs/cgroup/cpu/cpu.cfs_quota_us ]]; then
      quota=$(</sys/fs/cgroup/cpu/cpu.cfs_quota_us)
      period=$(</sys/fs/cgroup/cpu/cpu.cfs_period_us)
      ((quota > 0 && period > 0)) && printf '%.1f\n' "$(awk "BEGIN{print $quota/$period}")"
    fi
  fi
  if [[ -r /sys/fs/cgroup/pids.max ]]; then
    pids=$(</sys/fs/cgroup/pids.max)
  elif [[ -r /sys/fs/cgroup/pids/pids.max ]]; then
    pids=$(</sys/fs/cgroup/pids/pids.max)
  fi
  [[ $pids != "max" ]] && echo "pids=$pids"
}
get_cpu() {
  local temp_info="$Font_Cyan$Font_B${sinfo[cpu]}$Font_Suffix"
  ((ibar_step += 5))
  show_progress_bar "$temp_info" $((55 - ${sinfo[lcpu]})) &
  bar_pid="$!" && disown "$bar_pid"
  trap "kill_progress_bar" RETURN
  local lscpu_out proc_cpuinfo
  lscpu_out="$(LC_ALL=C lscpu 2>/dev/null)"
  proc_cpuinfo="$(</proc/cpuinfo)"
  cpuinfo[arch]=$(awk -F: '/Architecture/{print $2}' <<<"$lscpu_out" | xargs)
  [[ -z ${cpuinfo[arch]} ]] && cpuinfo[arch]=$(uname -m)
  cpuinfo[name]=$(awk -F: '/^Model name[[:space:]]*:/{print $2}' <<<"$lscpu_out" | xargs)
  [[ -z ${cpuinfo[name]} ]] && cpuinfo[name]=$(awk -F': +' '/model name/{print $2; exit}' <<<"$proc_cpuinfo")
  cpuinfo[name]="${cpuinfo[name]//(R)/}"
  cpuinfo[name]="${cpuinfo[name]//(TM)/}"
  cpuinfo[name]="${cpuinfo[name]//CPU /}"
  cpuinfo[name]="${cpuinfo[name]//w\/ /}"
  cpuinfo[op_mode]=$(awk -F: '/^CPU op-mode\(s\)[[:space:]]*:/{print $2}' <<<"$lscpu_out" | xargs)
  [[ ${cpuinfo[op_mode]} == *"32-bit"* && ${cpuinfo[op_mode]} == *"64-bit"* ]] && cpuinfo[op_mode]="32/64-bit"
  if [[ -z ${cpuinfo[op_mode]} ]]; then
    case "${cpuinfo[arch]}" in
      x86_64)
        cpuinfo[op_mode]="32/64-bit"
        ;;
      aarch64 | ppc64* | riscv64)
        cpuinfo[op_mode]="64-bit"
        ;;
      i[3-6]86 | armv7* | armv6*) cpuinfo[op_mode]="32-bit" ;;
    esac
  fi
  cpuinfo[family]=$(awk -F: '/^CPU family[[:space:]]*:/{print $2}' <<<"$lscpu_out" | xargs)
  [[ -z ${cpuinfo[family]} ]] && cpuinfo[family]=$(awk -F': +' '/cpu family/{print $2; exit}' <<<"$proc_cpuinfo")
  cpuinfo[stepping]=$(awk -F: '/^Stepping[[:space:]]*:/{print $2}' <<<"$lscpu_out" | xargs)
  [[ -z ${cpuinfo[stepping]} ]] && cpuinfo[stepping]=$(awk -F': +' '/stepping/{print $2; exit}' <<<"$proc_cpuinfo")
  cpuinfo[sockets]=$(awk -F: '/^Socket\(s\)[[:space:]]*:/{print $2}' <<<"$lscpu_out" | xargs)
  if [[ -z ${cpuinfo[sockets]} || ${cpuinfo[sockets]} == "0" ]]; then
    cpuinfo[sockets]=$(awk -F': +' '/physical id/{print $2}' <<<"$proc_cpuinfo" | sort -u | wc -l)
    [[ ${cpuinfo[sockets]} -eq 0 ]] && cpuinfo[sockets]=1
  fi
  cpuinfo[cores_per_socket]=$(awk -F: '/^Core\(s\) per socket[[:space:]]*:/{print $2}' <<<"$lscpu_out" | xargs)
  [[ -z ${cpuinfo[cores_per_socket]} ]] && cpuinfo[cores_per_socket]=$(awk -F': +' '/cpu cores/{print $2; exit}' <<<"$proc_cpuinfo")
  cpuinfo[threads_per_core]=$(awk -F: '/^Thread\(s\) per core[[:space:]]*:/{print $2}' <<<"$lscpu_out" | xargs)
  if [[ -z ${cpuinfo[threads_per_core]} ]]; then
    local logical physical
    logical=$(grep -c '^processor' <<<"$proc_cpuinfo")
    physical=$((cpuinfo[sockets] * cpuinfo[cores_per_socket]))
    [[ $physical -gt 0 ]] && cpuinfo[threads_per_core]=$((logical / physical))
    [[ -z ${cpuinfo[threads_per_core]} ]] && cpuinfo[threads_per_core]=1
  fi
  if [[ -n ${cpuinfo[sockets]} && -n ${cpuinfo[cores_per_socket]} ]] && ((cpuinfo[sockets] > 0 && cpuinfo[cores_per_socket] > 0)); then
    cpuinfo[cores]=$((cpuinfo[sockets] * cpuinfo[cores_per_socket]))
  fi
  if [[ -n ${cpuinfo[cores]} && -n ${cpuinfo[threads_per_core]} ]] && ((cpuinfo[cores] > 0 && cpuinfo[threads_per_core] > 0)); then
    cpuinfo[threads]=$((cpuinfo[cores] * cpuinfo[threads_per_core]))
  fi
  local cginfo cgcores
  cginfo=$(get_cgroup_cpu_and_pids)
  if [[ -n $cginfo ]]; then
    cgcores=$(grep -v '^pids=' <<<"$cginfo" | head -n1)
    [[ -n $cgcores ]] && cpuinfo[cores]="$cgcores"
    cpuinfo[cg_threads]=$(grep '^pids=' <<<"$cginfo" | cut -d= -f2)
  fi
  cpuinfo[mhz]=$(awk -F: '/^CPU MHz[[:space:]]*:/{print $2}' <<<"$lscpu_out" | xargs)
  cpuinfo[min_mhz]=$(awk -F: '/^CPU min MHz[[:space:]]*:/{printf "%d", $2}' <<<"$lscpu_out")
  cpuinfo[max_mhz]=$(awk -F: '/^CPU max MHz[[:space:]]*:/{printf "%d", $2}' <<<"$lscpu_out")
  [[ -z ${cpuinfo[mhz]} ]] && cpuinfo[mhz]=$(awk -F': +' '/cpu MHz/{print $2; exit}' <<<"$proc_cpuinfo")
  read cpu a b c idle rest </proc/stat
  total1=$((a + b + c + idle))
  idle1=$idle
  sleep 1
  read cpu a b c idle rest </proc/stat
  total2=$((a + b + c + idle))
  idle2=$idle
  cpuinfo[usage]=$(awk -v t1="$total1" -v t2="$total2" -v i1="$idle1" -v i2="$idle2" '
        BEGIN {
            usage = (1 - (i2 - i1) / (t2 - t1)) * 100
            printf "%d", usage + 0.5
        }')
  cpuinfo[L1d]=$(awk -F: '/^L1d cache[[:space:]]*:/{print $2}' <<<"$lscpu_out" | sed 's/([^)]*)//g' | xargs)
  cpuinfo[L1i]=$(awk -F: '/^L1i cache[[:space:]]*:/{print $2}' <<<"$lscpu_out" | sed 's/([^)]*)//g' | xargs)
  cpuinfo[L2]=$(awk -F: '/^L2 cache[[:space:]]*:/{print $2}' <<<"$lscpu_out" | sed 's/([^)]*)//g' | xargs)
  cpuinfo[L3]=$(awk -F: '/^L3 cache[[:space:]]*:/{print $2}' <<<"$lscpu_out" | sed 's/([^)]*)//g' | xargs)
  if [[ -z "${cpuinfo[L1d]}${cpuinfo[L1i]}${cpuinfo[L2]}${cpuinfo[L3]}" ]]; then
    local cache_kb
    cache_kb=$(awk -F': +' '/cache size/{print $2; exit}' <<<"$proc_cpuinfo")
    if [[ -n $cache_kb && -n ${cpuinfo[cores_per_socket]} ]]; then
      local cores total_kb
      cores=$((cpuinfo[sockets] * cpuinfo[cores_per_socket]))
      total_kb=$((${cache_kb% *} * cores))
      cpuinfo[cache_total]="$total_kb KB"
      cpuinfo[cache_fallback]=1
    fi
  fi
  cpuinfo[flags]=$(awk -F: '/^Flags[[:space:]]*:/{print $2}' <<<"$lscpu_out")
  [[ -z ${cpuinfo[flags]} ]] && cpuinfo[flags]=$(awk -F': +' '/flags/{print $2; exit}' <<<"$proc_cpuinfo")
  if [[ ${cpuinfo[arch]} =~ x86_64|i[3-6]86 ]]; then
    cpuinfo[vt]=$([[ ${cpuinfo[flags]} =~ vmx|svm ]] && echo 1)
    cpuinfo[aes]=$([[ ${cpuinfo[flags]} =~ aes ]] && echo 1)
    cpuinfo[avx2]=$([[ ${cpuinfo[flags]} =~ avx2 ]] && echo 1)
    cpuinfo[bmi]=$([[ ${cpuinfo[flags]} =~ bmi1|bmi2 ]] && echo 1)
    cpuinfo[ept]=$([[ ${cpuinfo[flags]} =~ ept|npt ]] && echo 1)
  else
    cpuinfo[el2]=$([[ ${cpuinfo[flags]} =~ el2 ]] && echo 1)
    cpuinfo[neon]=$([[ ${cpuinfo[flags]} =~ neon|asimd ]] && echo 1)
    cpuinfo[aes_sha]=$([[ ${cpuinfo[flags]} =~ aes|sha ]] && echo 1)
    cpuinfo[atomics]=$([[ ${cpuinfo[flags]} =~ atomics ]] && echo 1)
    cpuinfo[sve]=$([[ ${cpuinfo[flags]} =~ sve ]] && echo 1)
  fi
}
echo_cpu_temp() {
  declare -A min_temp
  declare -A max_temp
  local interval=5
  [[ -n $1 ]] && interval="$1"
  while :; do
    local found=0
    for zone in /sys/class/thermal/thermal_zone*; do
      [[ -r "$zone/type" && -r "$zone/temp" ]] || continue
      local type
      type=$(<"$zone/type")
      [[ $type =~ cpu|CPU|pkg|core|soc|x86 ]] || continue
      local t
      t=$(($(<"$zone/temp") / 1000))
      [[ $t -le 0 ]] && continue
      ((min_temp[0] == 0 || t < min_temp[0])) && min_temp[0]=$t
      ((t > max_temp[0])) && max_temp[0]=$t
      found=1
    done
    if ((found == 0)) && command -v sensors &>/dev/null; then
      local tctl
      tctl=$(sensors 2>/dev/null | awk '
                /Tctl:/ {
                    gsub(/[^0-9.]/,"",$2)
                    print int($2)
                    exit
                }')
      if [[ -n $tctl && $tctl -gt 0 ]]; then
        ((min_temp[0] == 0 || tctl < min_temp[0])) && min_temp[0]=$tctl
        ((tctl > max_temp[0])) && max_temp[0]=$tctl
        found=1
      fi
      if ((found == 0)); then
        local max_core=0
        while read -r v; do
          [[ $v -gt $max_core ]] && max_core="$v"
        done < <(sensors 2>/dev/null | awk '
                    /Core [0-9]+:|Package id/ {
                        if (match($0, /\+[0-9.]+°C/)) {
                            t=$0
                            sub(/.*\+/,"",t)
                            sub(/°C.*/,"",t)
                            print int(t)
                        }
                    }')
        if ((max_core > 0)); then
          ((min_temp[0] == 0 || max_core < min_temp[0])) && min_temp[0]=$max_core
          ((max_core > max_temp[0])) && max_temp[0]=$max_core
          found=1
        fi
      fi
    fi
    local out="["
    for i in "${!min_temp[@]}"; do
      out+="$i=${min_temp[$i]}/${max_temp[$i]} "
    done
    out="${out% }]"
    echo "$out"
    sleep "$interval"
  done
}
test_cpu_sysbench() {
  local fd3_open=0
  local test_on=0
  local test_pid
  cleanup_local() {
    [[ -n $test_pid && $test_on -eq 1 ]] && kill "$test_pid" 2>/dev/null
    ((fd3_open)) && exec 3<&-
    kill_progress_bar
    echo -ne "\r"
  }
  on_int() {
    cleanup_local
    echo ""
    exit 130
  }
  on_term() {
    cleanup_local
    echo ""
    exit 143
  }
  trap cleanup_local RETURN
  trap on_int INT
  trap on_term TERM
  local temp_info="$Font_Cyan$Font_B${sinfo[cpubench]}$Font_Suffix"
  ((ibar_step += 5))
  command -v sysbench &>/dev/null || return
  show_progress_bar "$temp_info" $((55 - ${sinfo[lcpubench]})) &
  bar_pid="$!" && disown "$bar_pid"
  local last_line=""
  exec 3< <(echo_cpu_temp 2)
  fd3_open=1
  test_on=1
  local test_pid=$!
  local out eps threads
  out="$(sysbench cpu --threads=1 --time=8 --events=0 --cpu-max-prime=10000 run 2>/dev/null)"
  ret=$?
  if ((ret != 0)) || ! grep -q "events per second" <<<"$out"; then
    out="$(sysbench --test=cpu --num-threads=1 --max-time=8 --cpu-max-prime=10000 run 2>/dev/null)"
  fi
  eps="$(awk -F: '/events per second/ {gsub(/^[ \t]+/, "", $2); print $2}' <<<"$out")"
  [[ $eps =~ ^[0-9]+(\.[0-9]+)?$ ]] && cpuinfo[sysbench_single]="$eps"
  threads="${cpuinfo[threads]:-${cpuinfo[cores]}}"
  [[ -z $threads || $threads -le 1 ]] && return
  out="$(sysbench cpu --threads="$threads" --time=8 --events=0 --cpu-max-prime=10000 run 2>/dev/null)"
  ret=$?
  if ((ret != 0)) || ! grep -q "events per second" <<<"$out"; then
    out="$(sysbench --test=cpu --num-threads="$threads" --max-time=8 --cpu-max-prime=10000 run 2>/dev/null)"
  fi
  eps="$(awk -F: '/events per second/ {gsub(/^[ \t]+/, "", $2); print $2}' <<<"$out")"
  [[ $eps =~ ^[0-9]+(\.[0-9]+)?$ ]] && cpuinfo[sysbench_multi]="$eps"
  [[ -n $test_pid ]] && kill "$test_pid" 2>/dev/null && test_on=0
  while read -r -t 1 line <&3; do
    last_line="$line"
  done
  cpuinfo[temp_count]=0
  cpuinfo[temp_min]=-1
  cpuinfo[temp_max]=-1
  for item in ${last_line#[}; do
    item="${item%]}"
    idx="${item%%=*}"
    val="${item#*=}"
    tmin="${val%/*}"
    tmax="${val#*/}"
    [[ $tmin =~ ^[0-9]+$ ]] || continue
    [[ $tmax =~ ^[0-9]+$ ]] || continue
    cpuinfo[temp${idx}_min]=$tmin
    cpuinfo[temp${idx}_max]=$tmax
    ((cpuinfo[temp_count]++))
    if ((cpuinfo[temp_min] < 0 || tmin < cpuinfo[temp_min])); then
      cpuinfo[temp_min]=$tmin
    fi
    if ((cpuinfo[temp_max] < 0 || tmax > cpuinfo[temp_max])); then
      cpuinfo[temp_max]=$tmax
    fi
  done
}
parse_geekbench_cpu_html() {
  local html="$1"
  [[ -z $html ]] && return 1
  _gb_key() {
    echo "$1" | sed -E '
            s/<[^>]+>//g;
            s/^[[:space:]]+|[[:space:]]+$//g;
            s/[[:space:]]+/_/g
        '
  }
  local mode=""
  local name="" score="" desc="" pct=""
  while IFS= read -r line; do
    [[ $line =~ \<h3\>Single-Core\ Performance\<\/h3\> ]] && {
      mode="s"
      continue
    }
    [[ $line =~ \<h3\>Multi-Core\ Performance\<\/h3\> ]] && {
      mode="m"
      continue
    }
    [[ -z $mode ]] && continue
    if [[ $line =~ \<td\ class=\'name\'\> ]]; then
      read -r name_line
      name="$(_gb_key "$name_line")"
      desc=""
      pct=""
      continue
    fi
    if [[ $line =~ \<td\ class=\'score\'\> ]]; then
      score=""
      desc=""
      while IFS= read -r l; do
        if [[ -z $score && $l =~ ^[[:space:]]*[0-9]+[[:space:]]*$ ]]; then
          score="$(sed 's/[^0-9]//g' <<<"$l")"
        fi
        if [[ $l =~ \<span\ class=\'description\'\> ]]; then
          desc="$(sed -E 's/<[^>]+>//g; s/^[[:space:]]+|[[:space:]]+$//g' <<<"$l")"
        fi
        [[ $l =~ \<\/td\> ]] && break
      done
      continue
    fi
    if [[ $line =~ benchmark-bar ]]; then
      if [[ $line =~ width:([0-9]+)% ]]; then
        pct="${BASH_REMATCH[1]}"
      fi
      if [[ -n $name && -n $score ]]; then
        cpuinfo["gb.$mode.i.$name"]="$score"
        [[ -n $desc ]] && cpuinfo["gb.$mode.i.$name.desc"]="$desc"
        [[ -n $pct ]] && cpuinfo["gb.$mode.i.$name.pct"]="$pct"
      fi
      name="" score="" desc="" pct=""
      continue
    fi
    if [[ $line =~ \<tr\ class=\'stacked-heading\'\> ]]; then
      read -r _
      read -r name_line
      read -r _
      read -r _
      read -r score_line
      local gname gscore gkey
      gname="$(_gb_key "$name_line")"
      gscore="$(sed 's/[^0-9]//g' <<<"$score_line")"
      if [[ $gname == "Single-Core_Score" || $gname == "Multi-Core_Score" ]]; then
        continue
      fi
      [[ -n $gname && -n $gscore ]] && cpuinfo["gb.$mode.g.$gname"]="$gscore"
    fi
  done <<<"$html"
}
test_cpu_gb5() {
  local mem_avail_mb swap_free_mb
  mem_avail_mb=$(awk '/MemAvailable:/ {print int($2/1024)}' /proc/meminfo)
  swap_free_mb=$(awk '/SwapFree:/ {print int($2/1024)}' /proc/meminfo)
  [[ $mem_avail_mb =~ ^[0-9]+$ ]] || mem_avail_mb=0
  [[ $swap_free_mb =~ ^[0-9]+$ ]] || swap_free_mb=0
  local need_swap=0
  local swap_file=""
  local target_total_mb=1200
  if ((mem_avail_mb < 950)); then
    if [[ ${osinfo[virt_kind]} == "container" || ${osinfo[virt_kind]} == "unknown" ]]; then
      return
    fi
    if ((mem_avail_mb + swap_free_mb < target_total_mb)); then
      local create_mb=$((target_total_mb - mem_avail_mb - swap_free_mb))
      ((create_mb < 128)) && create_mb=128
      local avail_disk_mb
      avail_disk_mb=$(df -Pm "$workdir" 2>/dev/null | awk 'NR==2 {print $4}')
      if ! [[ $avail_disk_mb =~ ^[0-9]+$ ]] || ((avail_disk_mb < create_mb + 100)); then
        return
      fi
      swap_file="$workdir/.gb5_tmp.swap"
      if fallocate -l "${create_mb}M" "$swap_file" 2>/dev/null || dd if=/dev/zero of="$swap_file" bs=1M count="$create_mb" status=none; then
        chmod 600 "$swap_file" && mkswap "$swap_file" >/dev/null 2>&1 && swapon "$swap_file" >/dev/null 2>&1 && need_swap=1
      else
        return
      fi
    fi
  fi
  local fd3_open=0
  local fd4_open=0
  local test_on=0
  local test_pid
  cleanup_local() {
    [[ -n $PROG_BAR_PID ]] && kill "$PROG_BAR_PID" 2>/dev/null
    [[ -n $test_pid && $test_on -eq 1 ]] && kill "$test_pid" 2>/dev/null
    [[ $need_swap -eq 1 ]] && {
      swapoff "$swap_file" 2>/dev/null
      [[ -n $swap_file ]] && rm -f "$swap_file"
    }
    ((fd3_open)) && exec 3<&-
    ((fd4_open)) && exec 4>&-
    echo -ne "\r"
  }
  on_int() {
    cleanup_local
    echo ""
    exit 130
  }
  on_term() {
    cleanup_local
    echo ""
    exit 143
  }
  trap cleanup_local RETURN
  trap on_int INT
  trap on_term TERM
  local temp_info="$Font_Cyan$Font_B${sinfo[cpumark]}"
  ((ibar_step += 10))
  coproc PROG_BAR {
    show_progress_bar "$temp_info" $((55 - ${sinfo[lcpumark]})) 1
  }
  exec 4>&"${PROG_BAR[1]}"
  fd4_open=1
  test_on=1
  local last_line=""
  exec 3< <(echo_cpu_temp)
  fd3_open=1
  local test_pid=$!
  cpuinfo[geekbench]=""
  if command -v geekbench5 &>/dev/null; then
    local url score
    url="$(geekbench5 --cpu 2>&1 | tee >(cat >&4) | grep -oE 'https://browser\.geekbench\.com/v5/cpu/[0-9]+' | head -n 1)" >/dev/null
    if [[ -n $url ]]; then
      local tmpresu=""
      local attempt
      for ((attempt = 1; attempt <= 5; attempt++)); do
        tmpresu="$(curl -sL --max-time 10 -A "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36" "$url")"
        if [[ -n $tmpresu ]] && grep -q "<div class='score'>" <<<"$tmpresu"; then
          break
        fi
        sleep 1
      done
      parse_geekbench_cpu_html "$tmpresu"
      local scores=($(echo "$tmpresu" | grep -o "<div class='score'>[0-9]\+</div>" | sed 's/[^0-9]//g'))
      local single_score="${scores[0]}"
      local multi_score="${scores[1]}"
      cpuinfo[url]="$url"
    fi
    [[ -n $single_score ]] && cpuinfo[geekbench_single]="$single_score"
    [[ -n $multi_score ]] && cpuinfo[geekbench_multi]="$multi_score"
  fi
  [[ -n $test_pid ]] && kill "$test_pid" 2>/dev/null && test_on=0
  while read -r -t 1 line <&3; do
    last_line="$line"
  done
  cpuinfo[temp_count]=0
  cpuinfo[temp_min]=-1
  cpuinfo[temp_max]=-1
  for item in ${last_line#[}; do
    item="${item%]}"
    idx="${item%%=*}"
    val="${item#*=}"
    tmin="${val%/*}"
    tmax="${val#*/}"
    [[ $tmin =~ ^[0-9]+$ ]] || continue
    [[ $tmax =~ ^[0-9]+$ ]] || continue
    [[ -z ${cpuinfo[temp${idx}_min]} || ${cpuinfo[temp${idx}_min]} -gt $tmin ]] && cpuinfo[temp${idx}_min]="$tmin"
    [[ -z ${cpuinfo[temp${idx}_max]} || ${cpuinfo[temp${idx}_max]} -lt $tmax ]] && cpuinfo[temp${idx}_max]="$tmax"
    ((cpuinfo[temp_count]++))
    if ((cpuinfo[temp_min] < 0 || tmin < cpuinfo[temp_min])); then
      cpuinfo[temp_min]=$tmin
    fi
    if ((cpuinfo[temp_max] < 0 || tmax > cpuinfo[temp_max])); then
      cpuinfo[temp_max]=$tmax
    fi
  done
}
