get_gpu() {
  local temp_info="$Font_Cyan$Font_B${sinfo[gpu]}$Font_Suffix"
  ((ibar_step += 20))
  show_progress_bar "$temp_info" $((55 - ${sinfo[lgpu]})) &
  bar_pid="$!" && disown "$bar_pid"
  trap "kill_progress_bar" RETURN
  gpuinfo=()
  gpuinfo[count]=0
  gpuinfo[has_dgpu]=0
  command -v lspci &>/dev/null || return
  local cpu_vendor
  local nvidia_idx=0
  cpu_vendor="$(awk -F: '/vendor_id/ {print $2; exit}' /proc/cpuinfo 2>/dev/null)"
  local -a nv_vram_list=()
  local -a nv_freq_list=()
  if command -v nvidia-smi &>/dev/null; then
    mapfile -t nv_vram_list < <(nvidia-smi --query-gpu=memory.total \
      --format=csv,noheader,nounits 2>/dev/null | awk '{print int(($1/1024)+0.5)}')
    mapfile -t nv_freq_list < <(nvidia-smi --query-gpu=clocks.max.graphics \
      --format=csv,noheader,nounits 2>/dev/null)
  fi
  for card in /sys/class/drm/card[0-9]*; do
    [[ -e "$card/device" ]] || continue
    local pci_addr name type vendor idx
    pci_addr="$(basename "$(readlink -f "$card/device")")"
    name="$(lspci -s "$pci_addr" 2>/dev/null | sed -E 's/.*: *//; s/Advanced Micro Devices, Inc\.//g; s/^[[:space:]]+|[[:space:]]+$//g')"
    [[ -z $name ]] && continue
    type=0
    if [[ $name == *NVIDIA* ]]; then
      type=1
      gpuinfo[has_dgpu]=1
    fi
    case "$name" in
      *NVIDIA*) vendor="NVIDIA" ;;
      *AMD* | *ATI* | *Radeon*) vendor="AMD" ;;
      *Intel*) vendor="Intel" ;;
      *) if
        [[ $type -eq 0 ]]
      then
        case "$cpu_vendor" in
          *Intel*)
            vendor="Intel"
            name="Intel $name"
            ;;
          *AMD*)
            vendor="AMD"
            name="AMD $name"
            ;;
          *) vendor="Unknown" ;;
        esac
      else
        vendor="Unknown"
      fi ;;
    esac
    idx="${gpuinfo[count]}"
    gpuinfo[item$idx.type]="$type"
    gpuinfo[item$idx.vendor]="$vendor"
    gpuinfo[item$idx.name]=$(echo "$name" | sed 's/Corporation //g')
    case "$vendor" in
      NVIDIA)
        type=1
        gpuinfo[has_dgpu]=1
        ;;
      AMD)
        if
          [[ -r "$card/device/mem_info_vram_total" ]]
        then
          vram_bytes=$(<"$card/device/mem_info_vram_total")
          if ((vram_bytes > 0)); then
            type=1
            gpuinfo[has_dgpu]=1
          else
            type=0
          fi
        else
          type=0
        fi
        ;;
      Intel) type=0 ;;
    esac
    local vram_gb=""
    local freq_max=""
    case "$vendor" in
      NVIDIA)
        vram_gb="${nv_vram_list[$nvidia_idx]}"
        freq_max="${nv_freq_list[$nvidia_idx]}"
        ((nvidia_idx++))
        ;;
      AMD)
        if
          [[ -r "$card/device/mem_info_vram_total" ]]
        then
          vram_gb=$(($(cat "$card/device/mem_info_vram_total") / 1024 / 1024 / 1024))
        fi
        if [[ -r "$card/device/pp_dpm_sclk" ]]; then
          freq_max="$(grep -oE '[0-9]+Mhz' "$card/device/pp_dpm_sclk" | sed 's/Mhz//' | sort -n | tail -n 1)"
        fi
        ;;
      Intel)
        if
          [[ -r "$card/device/mem_info_vram_total" ]]
        then
          vram_gb=$(($(cat "$card/device/mem_info_vram_total") / 1024 / 1024 / 1024))
        fi
        if [[ -r "$card/gt_max_freq_mhz" ]]; then
          freq_max="$(cat "$card/gt_max_freq_mhz")"
        elif [[ -r "$card/device/gt_max_freq_mhz" ]]; then
          freq_max="$(cat "$card/device/gt_max_freq_mhz")"
        fi
        ;;
    esac
    gpuinfo[item$idx.vram_gb]="$vram_gb"
    gpuinfo[item$idx.freq_max]="$freq_max"
    ((gpuinfo[count]++))
  done
  [[ ${gpuinfo[count]} -eq 0 ]] && return
  gpuinfo[driver]=0
  [[ -d /sys/module/nvidia || -d /sys/module/amdgpu || -d /sys/module/i915 ]] && gpuinfo[driver]=1
  gpuinfo[opencl]=0
  if command -v clinfo &>/dev/null; then
    clinfo &>/dev/null && gpuinfo[opencl]=1
  fi
  gpuinfo[cuda]=0
  if command -v nvidia-smi &>/dev/null; then
    nvidia-smi &>/dev/null && gpuinfo[cuda]=1
  fi
}
echo_gpu_temp() {
  declare -A min_temp
  declare -A max_temp
  while :; do
    if command -v nvidia-smi &>/dev/null; then
      local idx=0
      while read -r t; do
        [[ -z $t ]] && continue
        ((min_temp[$idx] == 0 || t < min_temp[$idx])) && min_temp[$idx]=$t
        ((t > max_temp[$idx])) && max_temp[$idx]=$t
        ((idx++))
      done < <(nvidia-smi --query-gpu=temperature.gpu \
        --format=csv,noheader,nounits 2>/dev/null)
    fi
    for card in /sys/class/drm/card[0-9]*; do
      [[ -r "$card/device/current_link_width" ]] || continue
      local idx="${card##*/card}"
      for t in "$card"/device/hwmon/hwmon*/temp*_input; do
        [[ -r $t ]] || continue
        t=$(($(cat "$t") / 1000))
        ((min_temp[$idx] == 0 || t < min_temp[$idx])) && min_temp[$idx]=$t
        ((t > max_temp[$idx])) && max_temp[$idx]=$t
        break
      done
    done
    local out="["
    for i in "${!min_temp[@]}"; do
      out+="$i=${min_temp[$i]}/${max_temp[$i]} "
    done
    out="${out% }]"
    echo "$out"
    sleep 5
  done
}
parse_geekbench_gpu_html() {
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
        gpuinfo["gb.$name"]="$score"
        [[ -n $desc ]] && gpuinfo["gb.$name.desc"]="$desc"
        [[ -n $pct ]] && gpuinfo["gb.$name.pct"]="$pct"
      fi
      name="" score="" desc="" pct=""
      continue
    fi
  done <<<"$html"
}
test_gpu() {
  local fd3_open=0
  local fd4_open=0
  local test_on=0
  local test_pid
  cleanup_local() {
    [[ -n $PROG_BAR_PID ]] && kill "$PROG_BAR_PID" 2>/dev/null
    [[ -n $test_pid && $test_on -eq 1 ]] && kill "$test_pid" 2>/dev/null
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
  local temp_info="$Font_Cyan$Font_B${sinfo[gpumark]}"
  ((ibar_step += 5))
  coproc PROG_BAR {
    show_progress_bar "$temp_info" $((55 - ${sinfo[lgpumark]})) 1
  }
  exec 4>&"${PROG_BAR[1]}"
  fd4_open=1
  test_on=1
  local last_line=""
  exec 3< <(echo_gpu_temp)
  fd3_open=1
  local test_pid=$!
  gpuinfo[geekbench]=""
  if [[ ${gpuinfo[has_dgpu]} == "1" ]] && command -v geekbench5 &>/dev/null; then
    local url score
    url="$(geekbench5 --compute 2>&1 | tee >(cat >&4) | grep -oE 'https://browser\.geekbench\.com/v5/compute/[0-9]+' | head -n 1)" >/dev/null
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
      parse_geekbench_gpu_html "$tmpresu"
      score="$(echo "$tmpresu" | grep -o "<div class='score'>[0-9]\+</div>" | sed 's/[^0-9]//g' | head -n 1)"
      score_type="$(echo "$tmpresu" | grep -o "<div class='note'>[^<]*</div>" | head -n 1 | sed -E "s@<div class='note'>([^[:space:]]+).*@\1@")"
      gpuinfo[url]="$url"
    fi
    [[ -n $score ]] && gpuinfo[geekbench]="$score"
    [[ -n $score_type ]] && gpuinfo[gb_type]="$score_type"
  fi
  [[ -n $test_pid ]] && kill "$test_pid" 2>/dev/null && test_on=0
  while read -r -t 1 line <&3; do
    last_line="$line"
  done
  gpuinfo[temp_count]=0
  gpuinfo[temp_min]=-1
  gpuinfo[temp_max]=-1
  for item in ${last_line#[}; do
    item="${item%]}"
    idx="${item%%=*}"
    val="${item#*=}"
    tmin="${val%/*}"
    tmax="${val#*/}"
    [[ $tmin =~ ^[0-9]+$ ]] || continue
    [[ $tmax =~ ^[0-9]+$ ]] || continue
    gpuinfo[temp${idx}_min]=$tmin
    gpuinfo[temp${idx}_max]=$tmax
    ((gpuinfo[temp_count]++))
    if ((gpuinfo[temp_min] < 0 || tmin < gpuinfo[temp_min])); then
      gpuinfo[temp_min]=$tmin
    fi
    if ((gpuinfo[temp_max] < 0 || tmax > gpuinfo[temp_max])); then
      gpuinfo[temp_max]=$tmax
    fi
  done
}
