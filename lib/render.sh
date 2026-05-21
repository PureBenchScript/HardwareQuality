show_head() {
  echo -ne "\r$(printf '%80s' | tr ' ' '+')\n"
  if [[ $mode_lite -eq 0 ]]; then
    if [ $fullinfo -eq 1 ]; then
      calc_padding "$(printf '%*s' "${shead[ltitle]}" '')$IP" 80
      echo -ne "\r$PADDING$Font_B${shead[title]}$Font_Cyan$IP$Font_Suffix\n"
    else
      calc_padding "$(printf '%*s' "${shead[ltitle]}" '')$IPhide" 80
      echo -ne "\r$PADDING$Font_B${shead[title]}$Font_Cyan$IPhide$Font_Suffix\n"
    fi
  else
    if [ $fullinfo -eq 1 ]; then
      calc_padding "$(printf '%*s' "${shead[ltitle_lite]}" '')$IP" 80
      echo -ne "\r$PADDING$Font_B${shead[title_lite]}$Font_Cyan$IP$Font_Suffix\n"
    else
      calc_padding "$(printf '%*s' "${shead[ltitle_lite]}" '')$IPhide" 80
      echo -ne "\r$PADDING$Font_B${shead[title_lite]}$Font_Cyan$IPhide$Font_Suffix\n"
    fi
  fi
  calc_padding "${shead[git]}" 80
  echo -ne "\r$PADDING$Font_U${shead[git]}$Font_Suffix\n"
  calc_padding "${shead[bash]}" 80
  echo -ne "\r$PADDING${shead[bash]}\n"
  echo -ne "\r${shead[ptime]}${shead[time]}  ${shead[ver]}\n"
  echo -ne "\r$(printf '%80s' | tr ' ' '+')\n"
}
mark_cpu() {
  local GB5M="${cpuinfo[geekbench_multi]:-0}"
  local GB5S="${cpuinfo[geekbench_single]:-0}"
  local T="${cpuinfo[cg_threads]:-0}"
  local A=42000
  local B=6000
  local C=3
  local D=21000
  local gb5_multi_norm
  local gb5_single_norm
  local base_score
  gb5_multi_norm=$(
    bc -l <<EOF
$A * (1 - e(-$GB5M / $B)) + $C * $GB5M
EOF
  )
  gb5_single_norm=$(
    bc -l <<EOF
$D * (1 - e(-$GB5S / $B))
EOF
  )
  base_score=$(
    bc -l <<EOF
$gb5_multi_norm + $gb5_single_norm
EOF
  )
  local factor=1.0
  ((cpuinfo[vt])) && factor=$(bc -l <<<"$factor * 1.03")
  ((cpuinfo[aes])) && factor=$(bc -l <<<"$factor * 1.04")
  ((cpuinfo[avx2])) && factor=$(bc -l <<<"$factor * 1.05")
  ((cpuinfo[bmi])) && factor=$(bc -l <<<"$factor * 1.02")
  ((cpuinfo[ept])) && factor=$(bc -l <<<"$factor * 1.02")
  ((cpuinfo[el2])) && factor=$(bc -l <<<"$factor * 1.03")
  ((cpuinfo[neon])) && factor=$(bc -l <<<"$factor * 1.02")
  ((cpuinfo[aes_sha])) && factor=$(bc -l <<<"$factor * 1.04")
  ((cpuinfo[atomics])) && factor=$(bc -l <<<"$factor * 1.02")
  ((cpuinfo[sve])) && factor=$(bc -l <<<"$factor * 1.05")
  local penalty
  local cgroup_factor
  if ((T <= 0)); then
    penalty=0
  elif ((T >= 500)); then
    penalty=0.2
  else
    penalty=$(
      bc -l <<EOF
x = (500 - $T) / 450
p = 0.20 + 0.50 * e(1.3 * l(x))
if (p > 0.70) p = 0.70
p
EOF
    )
  fi
  cgroup_factor=$(bc -l <<<"1 - $penalty")
  local final_score
  final_score=$(
    bc -l <<EOF
$base_score * $factor * $cgroup_factor
EOF
  )
  printf "%.0f\n" "$final_score"
}
mark_gpu() {
  local GB5_GPU="${gpuinfo[geekbench]:-0}"
  local GPU_base
  local VRAM_sum=0
  local GPU_count=0
  GPU_base=$(bc -l <<<"$GB5_GPU * 0.8")
  local i=0
  while :; do
    local vram_key="item$i.vram_gb"
    [[ -z ${gpuinfo[$vram_key]+x} ]] && break
    [[ -n ${gpuinfo[$vram_key]} ]] && VRAM_sum=$(bc -l <<<"$VRAM_sum + ${gpuinfo[$vram_key]}")
    ((GPU_count++))
    ((i++))
  done
  if ((GPU_count == 0)); then
    printf "%.0f\n" "$GPU_base"
    return
  fi
  local VRAM_avg
  VRAM_avg=$(bc -l <<<"$VRAM_sum / $GPU_count")
  local VRAM_factor
  VRAM_factor=$(
    bc -l <<EOF
x = $VRAM_avg / 12
f = 1 + 0.15 * (l(x) / l(2))
if (f < 0.70) f = 0.70
if (f > 1.30) f = 1.30
f
EOF
  )
  local GPU_score
  GPU_score=$(bc -l <<<"$GPU_base * $VRAM_factor")
  printf "%.0f\n" "$GPU_score"
}
mark_mem() {
  local READ_MBPS="${meminfo[read]:-0}"
  local WRITE_MBPS="${meminfo[write]:-0}"
  local LAT_NS="${meminfo[lat]:-0}"
  local MEM_KB="${meminfo[mem_total_kb]:-0}"
  local BALLOON="${meminfo[balloon]:-0}"
  local KSM="${meminfo[ksm]:-0}"
  local BASE=50000
  local MEM_GB
  MEM_GB=$(bc -l <<<"$MEM_KB / 1024 / 1024")
  local Capacity_factor
  Capacity_factor=$(
    bc -l <<EOF
x = $MEM_GB / 16 + 1
if (x <= 0) {
    f = 0
} else {
    f = e(0.6 * l(l(x) / l(2)))
}
f
EOF
  )
  local BW_factor
  BW_factor=$(
    bc -l <<EOF
if ($READ_MBPS <= 0 || $WRITE_MBPS <= 0) {
    f = 0
} else {
    bw = sqrt(($READ_MBPS / 25000) * ($WRITE_MBPS / 25000))
    f = e(0.75 * l(bw))
}
f
EOF
  )
  local Latency_factor
  if (($(bc -l <<<"$LAT_NS > 0"))); then
    Latency_factor=$(bc -l <<<"100 / $LAT_NS")
  else
    Latency_factor=0
  fi
  local Memory_perf_factor
  Memory_perf_factor=$(bc -l <<<"0.6 * $BW_factor + 0.4 * $Latency_factor")
  local Memory_score
  Memory_score=$(bc -l <<<"$BASE * $Capacity_factor * $Memory_perf_factor")
  local penalty_factor=1.0
  ((BALLOON)) && penalty_factor=$(bc -l <<<"$penalty_factor * 0.80")
  ((KSM)) && penalty_factor=$(bc -l <<<"$penalty_factor * 0.50")
  Memory_score=$(bc -l <<<"$Memory_score * $penalty_factor")
  printf "%.0f\n" "$Memory_score"
}
calc_capacity() {
  local gb="$1"
  bc -l <<<"
x = $gb / 1024 + 1
if (x <= 1) {
    0
} else {
    base = e(0.6 * l(l(x) / l(2)))
    bonus = 1 + 0.25 * (l(x) / l(2))
    base * bonus
}"
}
mark_disk() {
  local BASE=80000
  local DISK_B="${diskinfo[total]:-0}"
  local R_SEQ="${diskinfo[fio.read.1M_q8.bw]:-0}"
  local W_SEQ="${diskinfo[fio.write.1M_q8.bw]:-0}"
  local RR_Q32="${diskinfo[fio.randread.4K_q32.iops]:-0}"
  local RW_Q32="${diskinfo[fio.randwrite.4K_q32.iops]:-0}"
  local RR_Q1="${diskinfo[fio.randread.4K_q1.iops]:-0}"
  local has_hdd=0
  local has_ssd=0
  local has_nvme=0
  local HDD_GB=0
  local SSD_GB=0
  local NVME_GB=0
  local i=0
  while :; do
    local type_key="disk$i.type"
    local cap_key="disk$i.capacity"
    [[ -z ${diskinfo[$type_key]+x} ]] && break
    local dtype="${diskinfo[$type_key]}"
    local cap="${diskinfo[$cap_key]}"
    local val=$(echo "$cap" | grep -oE '[0-9.]+')
    local unit=$(echo "$cap" | grep -oE '[A-Za-z]+')
    local gb=0
    case "$unit" in
      MB) gb=$(bc -l <<<"$val/1024") ;;
      GB) gb="$val" ;;
      TB) gb=$(bc -l <<<"$val*1024") ;;
      PB) gb=$(bc -l <<<"$val*1024*1024") ;;
    esac
    case "$dtype" in
      HDD)
        has_hdd=1
        HDD_GB=$(bc -l <<<"$HDD_GB+$gb")
        ;;
      NVMe)
        has_nvme=1
        NVME_GB=$(bc -l <<<"$NVME_GB+$gb")
        ;;
      *)
        has_ssd=1
        SSD_GB=$(bc -l <<<"$SSD_GB+$gb")
        ;;
    esac
    ((i++))
  done
  if ((!has_hdd || (!has_ssd && !has_nvme))); then
    local DISK_GB
    DISK_GB=$(bc -l <<<"$DISK_B / 1024 / 1024 / 1024")
    local Disk_capacity_factor
    Disk_capacity_factor=$(
      bc -l <<EOF
x = $DISK_GB / 1024 + 1
if (x <= 1) {
    f = 0
} else {
    base = e(0.6 * l(l(x) / l(2)))
    bonus = 1 + 0.25 * (l(x) / l(2))
    f = base * bonus
}
f
EOF
    )
    local Seq_factor
    if (($(bc -l <<<"($R_SEQ>0)*($W_SEQ>0)"))); then
      Seq_factor=$(bc -l <<<"e(0.3*l(sqrt($R_SEQ*$W_SEQ)/500000))")
    else
      Seq_factor=0
    fi
    local Rand_factor
    if (($(bc -l <<<"($RR_Q32>0)*($RW_Q32>0)"))); then
      Rand_factor=$(bc -l <<<"e(0.3*l(sqrt($RR_Q32*$RW_Q32)/50000))")
    else
      Rand_factor=0
    fi
    local Latency_factor
    if (($(bc -l <<<"$RR_Q1>0"))); then
      Latency_factor=$(bc -l <<<"e(0.3*l($RR_Q1/8000))")
    else
      Latency_factor=0
    fi
    local Disk_perf_factor
    Disk_perf_factor=$(bc -l <<<"0.4*$Seq_factor + 0.4*$Rand_factor + 0.2*$Latency_factor")
    local Disk_score
    Disk_score=$(bc -l <<<"$BASE*0.20*$Disk_capacity_factor*$Disk_perf_factor")
    printf "%.0f\n" "$Disk_score"
    return
  fi
  local Seq_factor Rand_factor Latency_factor
  if (($(bc -l <<<"($R_SEQ>0)*($W_SEQ>0)"))); then
    Seq_factor=$(bc -l <<<"e(0.3*l(sqrt($R_SEQ*$W_SEQ)/500000))")
  else
    Seq_factor=0.8
  fi
  if (($(bc -l <<<"($RR_Q32>0)*($RW_Q32>0)"))); then
    Rand_factor=$(bc -l <<<"e(0.3*l(sqrt($RR_Q32*$RW_Q32)/50000))")
  else
    Rand_factor=0.8
  fi
  if (($(bc -l <<<"$RR_Q1>0"))); then
    Latency_factor=$(bc -l <<<"e(0.3*l($RR_Q1/8000))")
  else
    Latency_factor=0.8
  fi
  local Disk_perf_factor
  Disk_perf_factor=$(bc -l <<<"0.4*$Seq_factor + 0.4*$Rand_factor + 0.2*$Latency_factor")
  local HDD_perf SSD_perf NVME_perf
  if (($(bc -l <<<"$Disk_perf_factor < 0.85"))); then
    HDD_perf="$Disk_perf_factor"
    SSD_perf=1
    NVME_perf=1.5
  elif (($(bc -l <<<"$Disk_perf_factor > 1.3"))); then
    HDD_perf=0.6
    SSD_perf=1
    NVME_perf="$Disk_perf_factor"
  else
    HDD_perf=0.6
    SSD_perf="$Disk_perf_factor"
    NVME_perf=1.5
  fi
  local HDD_cap SSD_cap NVME_cap
  HDD_cap=$(calc_capacity "$HDD_GB")
  SSD_cap=$(calc_capacity "$SSD_GB")
  NVME_cap=$(calc_capacity "$NVME_GB")
  local HDD_score SSD_score NVME_score
  HDD_score=$(bc -l <<<"$BASE*0.20*$HDD_cap*$HDD_perf")
  SSD_score=$(bc -l <<<"$BASE*0.20*$SSD_cap*$SSD_perf")
  NVME_score=$(bc -l <<<"$BASE*0.20*$NVME_cap*$NVME_perf")
  local Disk_score
  Disk_score=$(bc -l <<<"$HDD_score + $SSD_score + $NVME_score")
  printf "%.0f\n" "$Disk_score"
}
get_mark() {
  if [[ $mode_skip != *"3"* && -n ${cpuinfo[geekbench_multi]} ]]; then
    markinfo[cpu]=$(mark_cpu)
  fi
  if [[ $mode_skip != *"4"* && -n ${gpuinfo[geekbench]} ]]; then
    markinfo[gpu]=$(mark_gpu)
  fi
  if [[ $mode_skip != *"5"* && -n ${meminfo[mem_total_kb]} ]]; then
    markinfo[mem]=$(mark_mem)
  fi
  if [[ $mode_skip != *"6"* && -n ${diskinfo[total]} ]]; then
    markinfo[disk]=$(mark_disk)
  fi
  local total=0
  local count=0
  for k in cpu gpu mem disk; do
    if [[ -n ${markinfo[$k]} ]]; then
      total=$(bc <<<"$total + ${markinfo[$k]}")
      ((count++))
    fi
  done
  markinfo[total]="$total"
  markinfo[count]="$count"
}
show_os() {
  echo -ne "\r${sos[title]}\n"
  echo -ne "\r$Font_Cyan${sos[virt]}$Font_Green${sos[${osinfo[virt]}]}$Font_Suffix\n"
  echo -ne "\r$Font_Cyan${sos[arch]}$Font_Green${osinfo[arch]}$Font_Suffix\n"
  echo -ne "\r$Font_Cyan${sos[os]}$Font_Green${osinfo[os]} ${osinfo[kernel]}$Font_Suffix\n"
  echo -ne "\r$Font_Cyan${sos[uptime]}$Font_Green${osinfo[d]} ${sos[d]} ${osinfo[h]} ${sos[h]} ${osinfo[m]} ${sos[m]}$Font_Suffix\n"
  echo -ne "\r$Font_Cyan${sos[load]}${sos[load1]}$Font_Green, ${sos[load5]}$Font_Green, ${sos[load15]}$Font_Suffix\n"
  local svc_part=""
  [[ -n ${osinfo[svcr]} && -n ${osinfo[svct]} ]] && svc_part="${sos[q]}${osinfo[svcr]}/${osinfo[svct]} ${sos[svc]}"
  local user_part=""
  [[ -n ${osinfo[user]} ]] && user_part="${osinfo[user]} ${sos[user]}${sos[q]}"
  echo -ne "\r$Font_Cyan${sos[status]}$Font_Green$user_part${osinfo[proc]} ${sos[proc]}$svc_part$Font_Suffix\n"
  echo -ne "\r$Font_Cyan${sos[loc]}$Font_Green${osinfo[lang]}, ${osinfo[charset]}, ${osinfo[tz]}${osinfo[tz_abbr]} ${osinfo[tz_offset]}$Font_Suffix\n"
}
show_mb() {
  local mbline
  local has_output=0
  echo -ne "\r${smb[title]}\n"
  mbline=""
  [[ -n ${mbinfo[board_vendor]} ]] && mbline+="${mbinfo[board_vendor]}"
  [[ -n ${mbinfo[board_name]} ]] && {
    [[ -n $mbline ]] && mbline+=", "
    mbline+="${mbinfo[board_name]}"
  }
  [[ -n ${mbinfo[board_version]} ]] && {
    [[ -n $mbline ]] && mbline+=", "
    mbline+="${smb[ver]}${mbinfo[board_version]}"
  }
  [[ -n ${mbinfo[board_serial]} ]] && {
    [[ -n $mbline ]] && mbline+=", "
    mbline+="SN:${mbinfo[board_serial]}"
  }
  if [[ -n $mbline ]]; then
    echo -ne "\r$Font_Cyan${smb[mb]}$Font_Black$Font_B$Font_U$Back_White$mbline$Font_Suffix\n"
    has_output=1
  fi
  mbline=""
  [[ -n ${mbinfo[bios_vendor]} ]] && mbline+="${mbinfo[bios_vendor]}"
  [[ -n ${mbinfo[bios_version]} ]] && {
    [[ -n $mbline ]] && mbline+=", "
    mbline+="${smb[ver]}${mbinfo[bios_version]}"
  }
  if [[ -n $mbline ]]; then
    echo -ne "\r$Font_Cyan${smb[bios]}$Font_Green$mbline$Font_Suffix\n"
    has_output=1
  fi
  if [[ -n ${mbinfo[pch_device]} || -n ${mbinfo[pci_root]} ]]; then
    local pch_clean=""
    local root_clean=""
    [[ -n ${mbinfo[pch_device]} ]] && pch_clean="$(echo "${mbinfo[pch_device]}" | sed -E 's/^[^:]*:[^:]*:[[:space:]]*//; s/[[:space:]]*\(rev [^)]+\)//')"
    [[ -n ${mbinfo[pci_root]} ]] && root_clean="$(echo "${mbinfo[pci_root]}" | sed -E 's/^[^:]*:[^:]*:[[:space:]]*//; s/[[:space:]]*\(rev [^)]+\)//')"
    if [[ -n $pch_clean ]]; then
      echo -ne "\r$Font_Cyan${smb[chip]}$Font_Green$pch_clean$Font_Suffix\n"
    elif [[ -n $root_clean ]]; then
      echo -ne "\r$Font_Cyan${smb[chip]}$Font_Green$root_clean$Font_Suffix\n"
    fi
    if [[ -n $pch_clean && -n $root_clean ]]; then
      echo -ne "\r          $Font_Green$root_clean$Font_Suffix\n"
    fi
    has_output=1
  fi
  if [[ -n ${mbinfo[audio_devices]} ]]; then
    declare -A audio_map=()
    local first=1
    while IFS= read -r line; do
      clean="$(echo "$line" | sed -E 's/^[^:]*:[^:]*:[[:space:]]*//; s/[[:space:]]*\(rev [^)]+\)//')"
      [[ -n $clean ]] && ((audio_map["$clean"]++))
    done <<<"${mbinfo[audio_devices]}"
    for dev in "${!audio_map[@]}"; do
      count=""
      [[ ${audio_map[$dev]} -gt 1 ]] && count=" × ${audio_map[$dev]}${smb[s]}"
      if [[ $first -eq 1 ]]; then
        echo -ne "\r$Font_Cyan${smb[audio]}$Font_Green$dev$count$Font_Suffix\n"
        first=0
      else
        echo -ne "\r          $Font_Green$dev$count$Font_Suffix\n"
      fi
      has_output=1
    done
  fi
  if [[ -n ${mbinfo[net_devices]} ]]; then
    declare -A net_map=()
    local first=1
    while IFS= read -r line; do
      clean="$(echo "$line" | sed -E 's/^[^:]*:[^:]*:[[:space:]]*//; s/[[:space:]]*\(rev [^)]+\)//')"
      [[ -n $clean ]] && ((net_map["$clean"]++))
    done <<<"${mbinfo[net_devices]}"
    for dev in "${!net_map[@]}"; do
      count=""
      [[ ${net_map[$dev]} -gt 1 ]] && count=" × ${net_map[$dev]}${smb[s]}"
      if [[ $first -eq 1 ]]; then
        echo -ne "\r$Font_Cyan${smb[net]}$Font_Green$dev$count$Font_Suffix\n"
        first=0
      else
        echo -ne "\r          $Font_Green$dev$count$Font_Suffix\n"
      fi
      has_output=1
    done
  fi
}
align_lines() {
  local cpuline1="$1"
  local cpuline2="$2"
  local -i cpulen1="$3"
  local -i cpulen2="$4"
  if [[ -z $cpuline1 || -z $cpuline2 ]]; then
    [[ -n $cpuline1 ]] && echo -ne "\r$Font_Cyan${scpu[cpu]}$Font_B$Font_U$Back_White$Font_Black$cpuline1$Font_Suffix\n"
    [[ -n $cpuline2 ]] && echo -ne "\r$Font_Cyan${scpu[cpu]}$Font_B$Font_U$Back_White$Font_Black$cpuline2$Font_Suffix\n"
    return
  fi
  local w1 w2 target diff
  w1=$(($(echo -n "$cpuline1" | wc -c) + cpulen2))
  w2=$(($(echo -n "$cpuline2" | wc -c) + cpulen1 + 4))
  if ((w1 < w2)); then
    diff=$((w2 - w1))
    cpuline1+="$Font_Suffix$Back_White$(printf '%*s' "$diff")"
  elif ((w1 > w2)); then
    diff=$((w1 - w2))
    cpuline2+="$Font_Suffix$Back_White$(printf '%*s' "$diff")"
  fi
  echo -ne "\r$Font_Cyan${scpu[cpu]}$Font_B$Font_U$Back_White$Font_Black$cpuline1$Font_Suffix\n"
  echo -ne "\r          $Font_B$Back_White$Font_Black ╚═ $cpuline2$Font_Suffix\n"
}
score_bar() {
  local score="$1"
  local low_min="$2"
  local mid_low="$3"
  local mid_high="$4"
  local high_max="$5"
  local seg_width=20
  local pos=1
  if ((score <= low_min)); then
    pos=1
  elif ((score < mid_low)); then
    pos=$((1 + (score - low_min) * seg_width / (mid_low - low_min)))
  elif ((score < mid_high)); then
    pos=$((21 + (score - mid_low) * seg_width / (mid_high - mid_low)))
  elif ((score < high_max)); then
    pos=$((41 + (score - mid_high) * seg_width / (high_max - mid_high)))
  else
    pos=60
  fi
  ((pos < 1)) && pos=1
  ((pos > 60)) && pos=60
  local bar=""
  local n
  if ((pos >= 1)); then
    n=$((pos < 20 ? pos : 20))
    if ((n > 0)); then
      bar+="$Back_Red$(printf "%${n}s")$Font_Suffix"
    fi
  fi
  if ((pos > 20)); then
    n=$((pos - 20 < 20 ? pos - 20 : 20))
    bar+="$Back_Yellow$(printf "%${n}s")$Font_Suffix"
  fi
  if ((pos > 40)); then
    n=$((pos - 40 < 20 ? pos - 40 : 20))
    bar+="$Back_Green$(printf "%${n}s")$Font_Suffix"
  fi
  local color bg
  if ((pos <= 20)); then
    color="$Font_Red"
    bg="$Back_Red"
  elif ((pos <= 40)); then
    color="$Font_Yellow"
    bg="$Back_Yellow"
  else
    color="$Font_Green"
    bg="$Back_Green"
  fi
  bar+="\b$bg$Font_White$Font_B|$Font_Suffix"
  echo -ne "$bar$Font_B$color$score$Font_Suffix"
}
cpu_gb_bar() {
  local text="$1"
  local pct="$2"
  local width=$((pct * 20 / 100))
  ((width < 1)) && width=1
  ((width > 20)) && width=20
  text=$(printf "%20s" "$text")
  local left="${text:0:width}"
  local right="${text:width}"
  local out=""
  if ((width > 0)); then
    out+="$Back_Cyan$Font_White$left$Font_Suffix"
  fi
  if ((width < 20)); then
    out+="$Font_Cyan$right$Font_Suffix"
  fi
  printf '%s' "$out"
}
show_geekbench_cpu_table() {
  local key name disp_name
  local s_score m_score s_desc s_pct m_desc m_pct
  local line
  local s_pct_max=0 scaled_s_pct
  declare -A seen
  for key in "${!cpuinfo[@]}"; do
    [[ $key =~ ^gb\.[sm]\.[gi]\.(.+)$ ]] || continue
    name="${BASH_REMATCH[1]}"
    name="${name%%.*}"
    seen["$name"]=1
  done
  for name in "${!seen[@]}"; do
    if [[ -n ${cpuinfo[gb.s.i.$name.pct]} ]]; then
      ((cpuinfo[gb.s.i.$name.pct] > s_pct_max)) && s_pct_max="${cpuinfo[gb.s.i.$name.pct]}"
    fi
  done
  for name in $(printf "%s\n" "${!seen[@]}" | sort); do
    if [[ -n ${cpuinfo[gb.s.g.$name]} || -n ${cpuinfo[gb.m.g.$name]} ]]; then
      s_score="${cpuinfo[gb.s.g.$name]}"
      m_score="${cpuinfo[gb.m.g.$name]}"
      disp_name="${name//_/ }"
      line=""
      line+="$Font_Cyan$(printf "%-22s" "$disp_name")"
      line+="$Font_Green$Font_B$(printf "%7s" "$s_score")$Font_Suffix"
      line+="$Font_Cyan    Single-Core Score||"
      line+="$Font_Green$Font_B$(printf "%7s" "$m_score")$Font_Suffix"
      line+="$Font_Cyan     Multi-Core Score$Font_Suffix"
      echo -ne "\r$line\n"
    fi
  done
  for name in $(printf "%s\n" "${!seen[@]}" | sort); do
    if [[ -z ${cpuinfo[gb.s.g.$name]} && -z ${cpuinfo[gb.m.g.$name]} ]]; then
      s_score="${cpuinfo[gb.s.i.$name]}"
      m_score="${cpuinfo[gb.m.i.$name]}"
      s_desc="${cpuinfo[gb.s.i.$name.desc]}"
      m_desc="${cpuinfo[gb.m.i.$name.desc]}"
      s_pct="${cpuinfo[gb.s.i.$name.pct]:-0}"
      m_pct="${cpuinfo[gb.m.i.$name.pct]:-0}"
      disp_name="${name//_/ }"
      if ((s_pct_max > 0)); then
        scaled_s_pct=$((s_pct * 100 / s_pct_max))
      else
        scaled_s_pct=0
      fi
      line=""
      line+="$Font_Cyan$(printf "%-22s" "$disp_name")"
      line+="$Font_Green$Font_B$(printf "%7s" "$s_score")"
      line+=" $Font_Suffix$(cpu_gb_bar "$s_desc" "$scaled_s_pct")"
      line+="$Font_Cyan||"
      line+="$Font_Green$Font_B$(printf "%7s" "$m_score")"
      line+=" $Font_Suffix$(cpu_gb_bar "$m_desc" "$m_pct")"
      echo -ne "\r$line\n"
    fi
  done
}
show_cpu() {
  local cpuline cpuline1 cpuline2 cpulen1 cpulen2
  echo -ne "\r${scpu[title]}\n"
  cpulen1=0
  cpuline1="${cpuinfo[name]}"
  if [[ -n ${cpuinfo[stepping]} ]]; then
    cpuline1+=" ${scpu[step]}${cpuinfo[stepping]}"
    ((cpulen1 += scpu[lstep]))
  fi
  if [[ -n ${cpuinfo[family]} ]]; then
    cpuline1+=" (${cpuinfo[family]}${scpu[gen]})"
    ((cpulen1 += scpu[lgen]))
  fi
  [[ -n ${cpuinfo[op_mode]} ]] && cpuline1+=" ${cpuinfo[op_mode]}"
  if [[ ${cpuinfo[sockets]} -gt 1 ]]; then
    cpuline1+=" × ${cpuinfo[sockets]}${scpu[num]}"
    ((cpulen1 += scpu[lnum] + 1))
  fi
  cpuline2=""
  cpulen2=0
  if [[ -n ${cpuinfo[cores]} && ${cpuinfo[cores]} -gt 0 ]]; then
    cpuline2+="${cpuinfo[cores]}${scpu[core]}"
    ((cpulen2 += scpu[lcore]))
  fi
  if [[ -n ${cpuinfo[cg_threads]} ]]; then
    cpuline2+=", ${scpu[limit1]}${cpuinfo[cg_threads]}${scpu[limit2]}"
    ((cpulen2 += scpu[llimit]))
  fi
  if [[ -n ${cpuinfo[threads]} && ${cpuinfo[threads]} -gt 0 && ${osinfo[virt_kind]} != "container" ]]; then
    [[ -n $cpuline2 ]] && cpuline2+=", "
    cpuline2+="${cpuinfo[threads]}${scpu[thread]}"
    ((cpulen2 += scpu[lthread]))
  fi
  if [[ -n ${cpuinfo[mhz]} ]]; then
    [[ -n $cpuline2 ]] && cpuline2+=", "
    cpuline2+="${cpuinfo[mhz]}MHz"
  fi
  [[ -n "${cpuinfo[min_mhz]}${cpuinfo[max_mhz]}" ]] && cpuline2+=" (${cpuinfo[min_mhz]}MHz ~ ${cpuinfo[max_mhz]}MHz)"
  if [[ -n ${cpuinfo[usage]} ]]; then
    cpuline2+=", ${scpu[usage]}${cpuinfo[usage]}%"
    ((cpulen2 += scpu[lusage]))
  fi
  align_lines "$cpuline1" "$cpuline2" "$cpulen1" "$cpulen2"
  if [[ ${cpuinfo[cache_fallback]} == "1" && -n ${cpuinfo[cache_total]} ]]; then
    echo -ne "\r$Font_Cyan${scpu[cache]}$Font_Green${cpuinfo[cache_total]}$Font_Suffix\n"
  elif [[ -n "${cpuinfo[L1d]}${cpuinfo[L1i]}${cpuinfo[L2]}${cpuinfo[L3]}" ]]; then
    cpuline="$Font_Cyan${scpu[cache]}$Font_Green"
    [[ -n ${cpuinfo[L1d]} ]] && cpuline+="L1d ${cpuinfo[L1d]},"
    [[ -n ${cpuinfo[L1i]} ]] && cpuline+=" L1i ${cpuinfo[L1i]},"
    [[ -n ${cpuinfo[L2]} ]] && cpuline+=" L2 ${cpuinfo[L2]},"
    [[ -n ${cpuinfo[L3]} ]] && cpuline+=" L3 ${cpuinfo[L3]}"
    cpuline="${cpuline%,}"
    cpuline="${cpuline#"${cpuline%%[![:space:]]*}"}"
    echo -ne "\r$cpuline$Font_Suffix\n"
  fi
  if [[ ${cpuinfo[arch]} =~ x86_64|i[3-6]86 ]]; then
    echo -ne "\r$Font_Cyan${scpu[flag]}$Font_Suffix"
    echo -ne "$([[ ${cpuinfo[vt]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") VT-x/AMD-V $Font_Suffix"
    echo -ne "  $([[ ${cpuinfo[aes]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") AES-NI $Font_Suffix"
    echo -ne "  $([[ ${cpuinfo[avx2]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") AVX2 $Font_Suffix"
    echo -ne "  $([[ ${cpuinfo[bmi]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") BMI1/2 $Font_Suffix"
    echo -ne "  $([[ ${cpuinfo[ept]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") EPT/NPT $Font_Suffix\n"
  else
    echo -ne "\r$Font_Cyan${scpu[flag]}$Font_Suffix"
    echo -ne "$([[ ${cpuinfo[el2]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") EL2 $Font_Suffix"
    echo -ne "  $([[ ${cpuinfo[neon]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") NEON $Font_Suffix"
    echo -ne "  $([[ ${cpuinfo[aes_sha]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") AES/SHA $Font_Suffix"
    echo -ne "  $([[ ${cpuinfo[atomics]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") Atomics $Font_Suffix"
    echo -ne "  $([[ ${cpuinfo[sve]} ]] && echo "$Back_Green ✔" || echo "$Back_Red ✘") SVE $Font_Suffix\n"
  fi
  if [[ -n ${cpuinfo[temp_count]} && ${cpuinfo[temp_count]} -gt 0 ]] && [[ (-n ${cpuinfo[sysbench_single]} && -n ${cpuinfo[sysbench_multi]}) || (-n ${cpuinfo[geekbench_single]} && -n ${cpuinfo[geekbench_multi]}) ]]; then
    local min_list=""
    local max_list=""
    for ((i = 0; i < cpuinfo[temp_count]; i++)); do
      [[ -n ${cpuinfo[temp${i}_min]} ]] && {
        [[ -n $min_list ]] && min_list+="$Font_Green/ "
        min_list+="$(temp_color "${cpuinfo[temp${i}_min]}")${cpuinfo[temp${i}_min]}℃ $Font_Suffix"
      }
      [[ -n ${cpuinfo[temp${i}_max]} ]] && {
        [[ -n $max_list ]] && max_list+="$Font_Green/ "
        max_list+="$(temp_color "${cpuinfo[temp${i}_max]}")${cpuinfo[temp${i}_max]}℃ $Font_Suffix"
      }
    done
    if [[ -n $min_list || -n $max_list ]]; then
      echo -ne "\r$Font_Cyan${scpu[temp]}$Font_Green${scpu[min]}$min_list     $Font_Green${scpu[max]}$max_list$Font_Suffix\n"
    fi
  fi
  if [[ -n ${cpuinfo[sysbench_single]} || -n ${cpuinfo[sysbench_multi]} ]]; then
    echo -ne "\r$Font_Cyan${scpu[sysbench]}$Font_Green"
    [[ -n ${cpuinfo[sysbench_single]} ]] && echo -ne "${scpu[singlet]} ${cpuinfo[sysbench_single]}     "
    [[ -n ${cpuinfo[sysbench_multi]} ]] && echo -ne "${scpu[multit]} ${cpuinfo[sysbench_multi]}"
    echo -ne "$Font_Suffix\n"
  fi
  if [[ -n ${cpuinfo[geekbench_single]} && -n ${cpuinfo[geekbench_multi]} ]]; then
    echo -ne "\r$Font_Cyan${scpu[base]}$Font_Suffix$Font_I${Back_Red}J1900 N5105 N100 670${Back_Yellow}0K 9900K 5900X 12900${Back_Green}K 14900K 7713 7995WX$Font_Suffix\n"
    local scoretest="$(score_bar ${cpuinfo[geekbench_single]} 0 4500 18000 80000)"
    echo -ne "\r$Font_Cyan${scpu[single]}$Font_Suffix$scoretest$Font_Suffix\n"
    scoretest="$(score_bar ${cpuinfo[geekbench_multi]} 0 4500 18000 80000)"
    echo -ne "\r$Font_Cyan${scpu[multi]}$Font_Suffix$scoretest$Font_Suffix\n"
  fi
  [[ mode_verbose -eq 1 ]] && show_geekbench_cpu_table
  if [[ -n ${cpuinfo[url]} ]]; then
    echo -ne "\r$Font_Cyan${scpu[url]}$Font_Green$Font_U${cpuinfo[url]}$Font_Suffix\n"
  fi
}
temp_color() {
  local t="$1"
  if ((t < 60)); then
    echo -ne "$Font_Green"
  elif ((t < 80)); then
    echo -ne "$Font_Yellow"
  else
    echo -ne "$Font_Red"
  fi
}
gpu_gb_bar() {
  local text="$1"
  local pct="$2"
  local width=$((pct * 50 / 100))
  ((width < 1)) && width=1
  ((width > 50)) && width=50
  text=$(printf "%50s" "$text")
  local left="${text:0:width}"
  local right="${text:width}"
  local out=""
  if ((width > 0)); then
    out+="$Back_Cyan$Font_White$left$Font_Suffix"
  fi
  if ((width < 50)); then
    out+="$Font_Cyan$right$Font_Suffix"
  fi
  printf '%s' "$out"
}
show_geekbench_gpu_table() {
  local key name disp_name
  local s_score m_score s_desc s_pct m_desc m_pct
  local line
  local s_pct_max=0 scaled_s_pct
  declare -A seen
  for key in "${!gpuinfo[@]}"; do
    [[ $key =~ ^gb\.(.+)$ ]] || continue
    name="${BASH_REMATCH[1]}"
    name="${name%%.*}"
    seen["$name"]=1
  done
  for name in $(printf "%s\n" "${!seen[@]}" | sort); do
    if [[ -z ${gpuinfo[gb.s.g.$name]} && -z ${gpuinfo[gb.m.g.$name]} ]]; then
      s_score="${gpuinfo[gb.$name]}"
      s_desc="${gpuinfo[gb.$name.desc]}"
      s_pct="${gpuinfo[gb.$name.pct]:-0}"
      disp_name="${name//_/ }"
      line=""
      line+="$Font_Cyan$(printf "%-22s" "$disp_name")"
      line+="$Font_Green$Font_B$(printf "%7s" "$s_score")"
      line+=" $Font_Suffix$(gpu_gb_bar "$s_desc" "$s_pct")"
      echo -ne "\r$line\n"
    fi
  done
}
show_gpu() {
  [[ ${gpuinfo[count]:-0} -eq 0 ]] && return
  echo -ne "\r${sgpu[title]}\n"
  local -A frqmemout
  for ((i = 0; i < gpuinfo[count]; i++)); do
    local parts=()
    if [[ -n ${gpuinfo[item$i.freq_max]} ]]; then
      parts+=("${gpuinfo[item$i.freq_max]}MHz")
    fi
    if [[ -n ${gpuinfo[item$i.vram_gb]} ]]; then
      parts+=("${gpuinfo[item$i.vram_gb]}GB")
    fi
    if ((${#parts[@]} > 0)); then
      frqmemout[$i]=$(
        IFS=" "
        echo "${parts[*]}"
      )
    else
      frqmemout[$i]=""
    fi
  done
  local -A gpulen
  local -A gpuline
  local gpumax=0
  local gpudiff=""
  for ((i = 0; i < gpuinfo[count]; i++)); do
    gpuline[$i]="[${sgpu[${gpuinfo[item$i.type]}]}]}]${gpuinfo[item$i.name]} ${frqmemout[$i]}"
    gpulen[$i]=$(($(echo -n "${gpuline[$i]}" | wc -c)))
    ((gpulen[$i] > gpumax)) && gpumax=$((gpulen[$i]))
  done
  for ((i = 0; i < gpuinfo[count]; i++)); do
    gpudiff=$(printf '%*s' "$((gpumax - gpulen[$i]))")
    if [[ $i -eq 0 ]]; then
      echo -ne "\r$Font_Cyan${sgpu[gpu]}$Font_B$Back_White$Font_Black[${sgpu[${gpuinfo[item$i.type]}]}]$Font_U${gpuinfo[item$i.name]} ${frqmemout[$i]}$Font_Suffix$Back_White$gpudiff$Font_Suffix\n"
    else
      echo -ne "\r          $Font_B$Back_White$Font_Black[${sgpu[${gpuinfo[item$i.type]}]}]$Font_U${gpuinfo[item$i.name]} ${frqmemout[$i]}$Font_Suffix$Back_White$gpudiff$Font_Suffix\n"
    fi
  done
  [[ ${gpuinfo[has_dgpu]} != "1" ]] && return
  [[ ${gpuinfo[driver]} == "1" ]] && drv_flag="$Back_Green ✔" || drv_flag="$Back_Red ✘"
  [[ ${gpuinfo[opencl]} == "1" ]] && cl_flag="$Back_Green ✔" || cl_flag="$Back_Red ✘"
  [[ ${gpuinfo[cuda]} == "1" ]] && cuda_flag="$Back_Green ✔" || cuda_flag="$Back_Red ✘"
  echo -ne "\r$Font_Cyan${sgpu[ft]}$Font_Suffix$drv_flag ${sgpu[driver]} $Font_Suffix   $cl_flag OpenCL $Font_Suffix   $cuda_flag CUDA $Font_Suffix\n"
  if [[ -n ${gpuinfo[geekbench]} ]]; then
    if [[ -n ${gpuinfo[temp_count]} && ${gpuinfo[temp_count]} -gt 0 ]]; then
      local min_list=""
      local max_list=""
      for ((i = 0; i < gpuinfo[temp_count]; i++)); do
        [[ -n ${gpuinfo[temp${i}_min]} ]] && {
          [[ -n $min_list ]] && min_list+="$Font_Green/ "
          min_list+="$(temp_color "${gpuinfo[temp${i}_min]}")${gpuinfo[temp${i}_min]}℃ $Font_Suffix"
        }
        [[ -n ${gpuinfo[temp${i}_max]} ]] && {
          [[ -n $max_list ]] && max_list+="$Font_Green/ "
          max_list+="$(temp_color "${gpuinfo[temp${i}_max]}")${gpuinfo[temp${i}_max]}℃ $Font_Suffix"
        }
      done
      if [[ -n $min_list || -n $max_list ]]; then
        echo -ne "\r$Font_Cyan${sgpu[temp]}$Font_Green${sgpu[min]}$min_list     $Font_Green${sgpu[max]}$max_list$Font_Suffix\n"
      fi
    fi
    local scoretest="$(score_bar ${gpuinfo[geekbench]} 0 40000 100000 500000)"
    echo -ne "\r$Font_Cyan${sgpu[base]}$Font_Suffix$Font_I${Back_Red}HD3000 GTX750 GTX970$Back_Yellow GTX1660 RTX2060 RTX${Back_Green}3070 RTX4080 RTX5090$Font_Suffix $Font_Green(${gpuinfo[gb_type]})$Font_Suffix\n"
    echo -ne "\r$Font_Cyan${sgpu[score]}$Font_Suffix$scoretest$Font_Suffix\n"
  fi
  [[ mode_verbose -eq 1 ]] && show_geekbench_gpu_table
  if [[ -n ${gpuinfo[url]} ]]; then
    echo -ne "\r$Font_Cyan${sgpu[url]}$Font_Green$Font_U${gpuinfo[url]}$Font_Suffix\n"
  fi
}
show_mem() {
  echo -ne "\r${smem[title]}\n"
  local last=-1
  local -A memlen
  local -A memline
  memline[f]="${smem[total]} ${meminfo[total]},  ${smem[used]} ${meminfo[used]}(${meminfo[mem_used_pct]}%),  ${smem[avail]} ${meminfo[avail]}(${meminfo[mem_avail_pct]}%)"
  memlen[f]=$(($(echo -n "${memline[f]}" | wc -c) - smem[ltotal]))
  local memmax=$((memlen[f]))
  for ((i = 0; i < ${meminfo[count]}; i++)); do
    p="mem$i"
    [[ -z ${meminfo[$p.size]} ]] && continue
    memline[$i]="[${meminfo[$p.slot]}]${meminfo[$p.vendor]} ${meminfo[$p.size]} ${meminfo[$p.type]} ${meminfo[$p.speed]} ${meminfo[$p.part]} SN:${meminfo[$p.serial]}"
    memlen[$i]=$(($(echo -n "${memline[$i]}" | wc -c) + 4))
    ((memlen[$i] > memmax)) && memmax=$((memlen[$i]))
  done
  for ((i = 0; i < ${meminfo[count]}; i++)); do
    [[ -n ${meminfo[mem$i.size]} ]] && last=$i
  done
  local memdiff=$(printf '%*s' "$((memmax - memlen[f]))")
  if [[ -n ${meminfo[total]} ]]; then
    echo -ne "\r$Font_Cyan${smem[mem]}$Font_B$Font_U$Back_White$Font_Black${smem[total]} ${meminfo[total]},  ${smem[used]} ${meminfo[used]}(${meminfo[mem_used_pct]}%),  ${smem[avail]} ${meminfo[avail]}(${meminfo[mem_avail_pct]}%)$Font_Suffix$Back_White$memdiff$Font_Suffix\n"
  fi
  for ((i = 0; i < ${meminfo[count]}; i++)); do
    p="mem$i"
    [[ -z ${meminfo[$p.size]} ]] && continue
    memdiff=$(printf '%*s' "$((memmax - memlen[$i]))")
    if [[ $i -eq $last ]]; then
      prefix="          $Font_B$Back_White$Font_Black ╚═ "
    else
      prefix="          $Font_B$Back_White$Font_Black ╠═ "
    fi
    echo -ne "\r$prefix[${meminfo[$p.slot]}]${meminfo[$p.vendor]} ${meminfo[$p.size]} ${meminfo[$p.type]} ${meminfo[$p.speed]} ${meminfo[$p.part]} SN:${meminfo[$p.serial]}$memdiff$Font_Suffix\n"
  done
  if [[ -n ${meminfo[swap_total]} ]]; then
    echo -ne "\r$Font_Cyan${smem[swap]}$Font_Green${smem[total]} ${meminfo[swap_total]},  ${smem[used]} ${meminfo[swap_used]}(${meminfo[swap_used_pct]}%),  ${smem[avail]} ${meminfo[swap_avail]}(${meminfo[swap_avail_pct]}%)$Font_Suffix\n"
  fi
  if [[ ${osinfo[virt]} == "kvm" ]]; then
    local balloon_flag ksm_flag
    [[ ${meminfo[balloon]} == "1" ]] && balloon_flag="$Back_Red ✔" || balloon_flag="$Back_Green ✘"
    [[ ${meminfo[ksm]} == "1" ]] && ksm_flag="$Back_Red ✔" || ksm_flag="$Back_Green ✘"
    echo -ne "\r$Font_Cyan${smem[reuse]}$Font_Suffix$balloon_flag ${smem[balloon]} $Font_Suffix   $ksm_flag ${smem[ksm]} $Font_Suffix\n"
  fi
  if [[ ${osinfo[virt]} == "lxc" ]] && [[ -n ${meminfo[neighbor]} ]] && ((meminfo[neighbor] > 0)); then
    if ((meminfo[neighbor] <= 200)); then
      ncolor="$Font_Green"
    elif ((meminfo[neighbor] <= 500)); then
      ncolor="$Font_Yellow"
    else
      ncolor="$Font_Red"
    fi
    echo -ne "\r$Font_Cyan${smem[nb]}$ncolor${meminfo[neighbor]} ${smem[nbnum]}$Font_Suffix\n"
  fi
  local out=""
  if [[ -n ${meminfo[read]} ]]; then
    if (($(awk "BEGIN{print (${meminfo[read]} < 15000)}"))); then
      c="$Font_Red"
    elif (($(awk "BEGIN{print (${meminfo[read]} < 30000)}"))); then
      c="$Font_Yellow"
    else
      c="$Font_Green"
    fi
    out+="$c${smem[read]} ${meminfo[read]} MB/s$Font_Suffix    "
  fi
  if [[ -n ${meminfo[write]} ]]; then
    if (($(awk "BEGIN{print (${meminfo[write]} < 15000)}"))); then
      c="$Font_Red"
    elif (($(awk "BEGIN{print (${meminfo[write]} < 30000)}"))); then
      c="$Font_Yellow"
    else
      c="$Font_Green"
    fi
    out+="$c${smem[write]} ${meminfo[write]} MB/s$Font_Suffix    "
  fi
  if [[ -n ${meminfo[lat]} ]]; then
    if ((meminfo[lat] > 200)); then
      c="$Font_Red"
    elif ((meminfo[lat] > 100)); then
      c="$Font_Yellow"
    else
      c="$Font_Green"
    fi
    out+="$c${smem[lat]} ${meminfo[lat]} ns$Font_Suffix"
  fi
  [[ -n $out ]] && echo -ne "\r$Font_Cyan${smem[sysbench]}$out\n"
}
cap_to_bytes() {
  local s="$1"
  [[ -z $s ]] && return
  awk '
        BEGIN {
            v = s
        }
    ' s="$s" '
        {
            if ($0 ~ /TB$/) {
                sub(/TB$/, "", $0)
                printf "%.0f", $0 * 1024 * 1024 * 1024 * 1024
            } else if ($0 ~ /GB$/) {
                sub(/GB$/, "", $0)
                printf "%.0f", $0 * 1024 * 1024 * 1024
            }
        }
    '
}
rw_to_bytes() {
  local s="$1"
  [[ -z $s ]] && return
  awk '
        {
            if ($0 ~ /TB$/) {
                sub(/TB$/, "", $0)
                printf "%.0f", $0 * 1024 * 1024 * 1024 * 1024
            } else if ($0 ~ /GB$/) {
                sub(/GB$/, "", $0)
                printf "%.0f", $0 * 1024 * 1024 * 1024
            }
        }
    ' <<<"$s"
}
fio_bar_width() {
  local mb="$1"
  local min=1
  local max=10000
  awk -v v="$mb" -v min="$min" -v max="$max" '
        BEGIN {
            if (v <= min) { print 1; exit }
            if (v >= max) { print 16; exit }
            # 对数映射
            w = (log(v) - log(min)) / (log(max) - log(min)) * 16
            if (w < 1) w = 1
            if (w > 16) w = 16
            printf "%d", int(w + 0.5)
        }
    '
}
fio_bar_width_mode() {
  local mb="$1"
  local min=1
  local max=20000
  awk -v v="$mb" -v min="$min" -v max="$max" '
        BEGIN {
            if (v <= min) { print 1; exit }
            if (v >= max) { print 34; exit }
            w = (log(v) - log(min)) / (log(max) - log(min)) * 34
            if (w < 1) w = 1
            if (w > 34) w = 34
            printf "%d", int(w + 0.5)
        }
    '
}
fio_bar_color() {
  local mb="$1"
  local scenario="$2"
  case "$scenario" in
    rnd4K_q1)
      (($(awk "BEGIN{print ($mb < 5)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 50)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    rnd4K_q32)
      (($(awk "BEGIN{print ($mb < 20)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 500)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    seq1M_q1)
      (($(awk "BEGIN{print ($mb < 100)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 1000)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    seq1M_q8)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 2000)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    *) echo "$Back_Black" ;;
  esac
}
fio_bar_color_mode() {
  local mb="$1"
  local scenario="$2"
  case "$scenario" in
    512B_q4)
      (($(awk "BEGIN{print ($mb < 10)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 25)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    1K_q4)
      (($(awk "BEGIN{print ($mb < 20)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 50)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    2K_q4)
      (($(awk "BEGIN{print ($mb < 40)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 100)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    4K_q4)
      (($(awk "BEGIN{print ($mb < 90)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 180)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    8K_q4)
      (($(awk "BEGIN{print ($mb < 120)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 300)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    16K_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 500)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    32K_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 700)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    64K_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 900)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    128K_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 1200)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    256K_q4 | 512K_q4 | 1M_q4 | 2M_q4 | 4M_q4 | 8M_q4 | 16M_q4 | 32M_q4 | 64M_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Back_Red" && return
      (($(awk "BEGIN{print ($mb < 2000)}"))) && echo "$Back_Yellow" && return
      echo "$Back_Green"
      ;;
    *) echo "$Back_Black" ;;
  esac
}
fio_font_color() {
  local mb="$1"
  local scenario="$2"
  case "$scenario" in
    rnd4K_q1)
      (($(awk "BEGIN{print ($mb < 5)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 50)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    rnd4K_q32)
      (($(awk "BEGIN{print ($mb < 20)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 500)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    seq1M_q1)
      (($(awk "BEGIN{print ($mb < 100)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 1000)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    seq1M_q8)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 2000)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    *) echo "$Font_Green" ;;
  esac
}
fio_font_color_mode() {
  local mb="$1"
  local scenario="$2"
  case "$scenario" in
    512B_q4)
      (($(awk "BEGIN{print ($mb < 10)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 25)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    1K_q4)
      (($(awk "BEGIN{print ($mb < 20)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 50)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    2K_q4)
      (($(awk "BEGIN{print ($mb < 40)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 100)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    4K_q4)
      (($(awk "BEGIN{print ($mb < 90)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 180)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    8K_q4)
      (($(awk "BEGIN{print ($mb < 120)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 300)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    16K_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 500)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    32K_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 700)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    64K_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 900)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    128K_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 1200)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    256K_q4 | 512K_q4 | 1M_q4 | 2M_q4 | 4M_q4 | 8M_q4 | 16M_q4 | 32M_q4 | 64M_q4)
      (($(awk "BEGIN{print ($mb < 150)}"))) && echo "$Font_Red" && return
      (($(awk "BEGIN{print ($mb < 2000)}"))) && echo "$Font_Yellow" && return
      echo "$Font_Green"
      ;;
    *) echo "$Font_Green" ;;
  esac
}
fio_paint_bar() {
  local text="$1"
  local mb="$2"
  local scenario="$3"
  local width color
  width="$(fio_bar_width "$mb")"
  color="$(fio_bar_color "$mb" "$scenario")"
  fcolor="$(fio_font_color "$mb" "$scenario")"
  printf "%b%s%b%s" \
    "$color" \
    "${text:0:width}" \
    "$Font_Suffix$fcolor" \
    "${text:width}$Font_Suffix"
}
fio_paint_bar_mode() {
  local text="$1"
  local mb="$2"
  local scenario="$3"
  local width color fcolor
  width="$(fio_bar_width_mode "$mb")"
  color="$(fio_bar_color_mode "$mb" "$scenario")"
  fcolor="$(fio_font_color_mode "$mb" "$scenario")"
  printf "%b%s%b%s" \
    "$color" \
    "${text:0:width}" \
    "$Font_Suffix$fcolor" \
    "${text:width}$Font_Suffix"
}
fmt_fio_cell() {
  local bw_kb="$1"
  local iops="$2"
  local scenario="$3"
  local bw_s iops_s bw_mb
  [[ -z $bw_kb || -z $iops ]] && {
    echo "                "
    return
  }
  bw_mb=$(awk -v kb="$bw_kb" 'BEGIN{printf "%.6f", kb/1024}')
  if ((bw_kb < 1024)); then
    bw_s="${bw_kb}KB/s"
  else
    bw_mb=$(awk -v kb="$bw_kb" 'BEGIN{printf "%.6f", kb/1024}')
    if (($(awk -v v="$bw_mb" 'BEGIN{print (v < 10)}'))); then
      bw_s="$(awk -v v="$bw_mb" 'BEGIN{printf "%.2fMB/s", v}')"
    elif (($(awk -v v="$bw_mb" 'BEGIN{print (v < 100)}'))); then
      bw_s="$(awk -v v="$bw_mb" 'BEGIN{printf "%.1fMB/s", v}')"
    else
      bw_s="$(awk -v v="$bw_mb" 'BEGIN{printf "%.0fMB/s", v}')"
    fi
  fi
  if ((iops < 1000)); then
    iops_s="$iops"
  elif ((iops < 10000)); then
    iops_s="$(awk -v v="$iops" 'BEGIN{printf "%.1fk", v/1000}')"
  elif ((iops < 1000000)); then
    iops_s="$(((iops + 500) / 1000))k"
  elif ((iops < 10000000)); then
    iops_s="$(awk -v v="$iops" 'BEGIN{printf "%.1fm", v/1000000}')"
  else
    iops_s="$(((iops + 500000) / 1000000))m"
  fi
  local cell
  cell="$(printf "%-11s%5s" "$bw_s" "$iops_s")"
  fio_paint_bar "$cell" "$bw_mb" "$scenario"
}
fmt_fio_cell_mode() {
  local bw_kb="$1"
  local iops="$2"
  local scenario="$3"
  local bw_mb bw_s iops_s cell
  [[ -z $bw_kb || -z $iops ]] && {
    printf "%-34s" ""
    return
  }
  bw_mb=$(awk -v kb="$bw_kb" 'BEGIN{printf "%.6f", kb/1024}')
  if ((bw_kb < 1024)); then
    bw_s="${bw_kb}KB/s"
  elif (($(awk "BEGIN{print ($bw_mb < 10)}"))); then
    bw_s="$(awk -v v="$bw_mb" 'BEGIN{printf "%.2fMB/s", v}')"
  elif (($(awk "BEGIN{print ($bw_mb < 100)}"))); then
    bw_s="$(awk -v v="$bw_mb" 'BEGIN{printf "%.1fMB/s", v}')"
  else
    bw_s="$(awk -v v="$bw_mb" 'BEGIN{printf "%.0fMB/s", v}')"
  fi
  if ((iops < 1000)); then
    iops_s="$iops"
  elif ((iops < 10000)); then
    iops_s="$(awk -v v="$iops" 'BEGIN{printf "%.1fk", v/1000}')"
  elif ((iops < 1000000)); then
    iops_s="$(((iops + 500) / 1000))k"
  else
    iops_s="$(awk -v v="$iops" 'BEGIN{printf "%.1fm", v/1000000}')"
  fi
  cell="$(printf "%-16s%18s" "$bw_s" "$iops_s")"
  fio_paint_bar_mode "$cell" "$bw_mb" "$scenario"
}
show_disk() {
  echo -ne "\r${sdisk[title]}\n"
  local -A disklen
  local -A diskline
  local -A smartlen
  local -A smartline
  disklen[f]=0
  diskline[f]=""
  if [[ -n ${diskinfo[count]} && ${diskinfo[count]} -gt 0 ]]; then
    diskline[f]="${sdisk[count]}${diskinfo[count]}"
    disklen[f]=$((disklen[f] - sdisk[lcount]))
  fi
  if [[ -n ${diskinfo[total]} && ${diskinfo[total]} -gt 0 ]]; then
    [[ -n ${diskline[f]} ]] && diskline[f]+=",  "
    diskline[f]+="${sdisk[total]}$(fmt_bytes "${diskinfo[total]}")"
    disklen[f]=$((disklen[f] - sdisk[ltotal]))
  fi
  if [[ -n ${diskinfo[used]} && ${diskinfo[used]} -gt 0 && -n ${diskinfo[p_used]} ]]; then
    [[ -n ${diskline[f]} ]] && diskline[f]+=",  "
    diskline[f]+="${sdisk[used]}$(fmt_bytes "${diskinfo[used]}")(${diskinfo[p_used]}%)"
    disklen[f]=$((disklen[f] - sdisk[lused]))
  fi
  if [[ -n ${diskinfo[avail]} && ${diskinfo[avail]} -gt 0 && -n ${diskinfo[p_avail]} ]]; then
    [[ -n ${diskline[f]} ]] && diskline[f]+=",  "
    diskline[f]+="${sdisk[avail]}$(fmt_bytes "${diskinfo[avail]}")(${diskinfo[p_avail]}%)"
    disklen[f]=$((disklen[f] - sdisk[lavail]))
  fi
  disklen[f]=$((disklen[f] + $(echo -n "${diskline[f]}" | wc -c)))
  local diskmax=$((disklen[f]))
  local i
  for ((i = 1; i <= diskinfo[count]; i++)); do
    local name type
    [[ -z ${diskinfo[disk$i.capacity]} || -z ${diskinfo[disk$i.name]} || -z ${diskinfo[disk$i.type]} || -z ${diskinfo[disk$i.model]} ]] && continue
    name="${diskinfo[disk$i.name]}"
    type="${diskinfo[disk$i.type]}"
    diskline[$i]="[$name"
    [[ $type != "NVMe" ]] && diskline[$i]+=" $type"
    diskline[$i]+="]"
    [[ -n ${diskinfo[disk$i.model]} ]] && diskline[$i]+="${diskinfo[disk$i.model]}"
    [[ -n ${diskinfo[disk$i.serial]} ]] && diskline[$i]+=" SN:${diskinfo[disk$i.serial]}"
    [[ -n ${diskinfo[disk$i.capacity]} ]] && diskline[$i]+=" ${diskinfo[disk$i.capacity]}"
    [[ -n ${diskinfo[disk$i.rpm]} ]] && diskline[$i]+=" ${diskinfo[disk$i.rpm]}"
    [[ -n ${diskinfo[disk$i.form]} ]] && diskline[$i]+=" ${diskinfo[disk$i.form]}"
    disklen[$i]=$(($(echo -n "${diskline[$i]}" | wc -c) + 4))
    ((disklen[$i] > diskmax)) && diskmax=$((disklen[$i]))
    smartline[$i]=""
    smartlen[$i]=0
    if [[ -n ${diskinfo[disk$i.pcycle]} ]]; then
      local pc_color="$Font_Green"
      ((pc >= 10000)) && pc_color="$Font_Yellow"
      smartline[$i]+="$pc_color${sdisk[po]}${diskinfo[disk$i.pcycle]}${sdisk[times]}$Font_Black "
      smartlen[$i]=$((smartlen[$i] - sdisk[lpo] - 10))
    fi
    if [[ -n ${diskinfo[disk$i.poh]} ]]; then
      local poh="${diskinfo[disk$i.poh]}"
      if ((poh <= 30000)); then
        smartline[$i]+="$Font_Green${poh}h$Font_Black "
      else
        smartline[$i]+="$Font_Yellow${poh}h$Font_Black "
      fi
      smartlen[$i]=$((smartlen[$i] - 10))
    fi
    if [[ -n ${diskinfo[disk$i.temp]} ]]; then
      local t="${diskinfo[disk$i.temp]}"
      local tc="$Font_Green"
      case "${diskinfo[disk$i.type]}" in
        HDD)
          ((t > 50)) && tc="$Font_Red"
          ((t >= 40 && t <= 50)) && tc="$Font_Yellow"
          ;;
        SSD)
          ((t > 65)) && tc="$Font_Red"
          ((t >= 50 && t <= 65)) && tc="$Font_Yellow"
          ;;
        NVMe)
          ((t > 75)) && tc="$Font_Red"
          ((t >= 60 && t <= 75)) && tc="$Font_Yellow"
          ;;
      esac
      smartline[$i]+="$tc$t℃ $Font_Black "
      smartlen[$i]=$((smartlen[$i] - 12))
    fi
    if [[ ${diskinfo[disk$i.type]} == "HDD" ]]; then
      for id in 1 5 187 196 197 198; do
        v="${diskinfo[disk$i.smart_$id]}"
        [[ -z $v ]] && continue
        if [[ $v == "0" ]]; then
          smartline[$i]+="$Font_Green✔$(printf "%02X" "$id")$Font_Black "
        else
          smartline[$i]+="$Font_Red✘$(printf "%02X" "$id")$Font_Black "
        fi
        smartlen[$i]=$((smartlen[$i] - 12))
      done
    elif [[ ${diskinfo[disk$i.type]} == "SSD" ]]; then
      if [[ -n ${diskinfo[disk$i.read_raw]} && -n ${diskinfo[disk$i.write_raw]} ]]; then
        local r_disp="$(fmt_rw "${diskinfo[disk$i.read_raw]}")"
        local w_disp="$(fmt_rw "${diskinfo[disk$i.write_raw]}")"
        local cap_b="$(cap_to_bytes "${diskinfo[disk$i.capacity]}")"
        local w_b="${diskinfo[disk$i.write_raw]}"
        local wc="$Font_Green"
        if [[ -n $cap_b && -n $w_b ]]; then
          ((w_b > cap_b * 1000)) && wc="$Font_Yellow"
        fi
        smartline[$i]+="${wc}R/W:$r_disp/$w_disp$Font_Black "
        smartlen[$i]=$((smartlen[$i] - 10))
      fi
      if [[ -n ${diskinfo[disk$i.life]} ]]; then
        local life="${diskinfo[disk$i.life]}"
        local lc="$Font_Green"
        ((life < 30)) && lc="$Font_Red"
        ((life >= 30 && life < 80)) && lc="$Font_Yellow"
        smartline[$i]+="$lc${sdisk[lf]}$life%$Font_Black "
        smartlen[$i]=$((smartlen[$i] - sdisk[llf] - 10))
      fi
    elif [[ ${diskinfo[disk$i.type]} == "NVMe" ]]; then
      local nvme_parts=()
      if [[ -n ${diskinfo[disk$i.read_tb]} && -n ${diskinfo[disk$i.write_tb]} ]]; then
        local cap_b="$(cap_to_bytes "${diskinfo[disk$i.capacity]}")"
        local w_b="$(rw_to_bytes "${diskinfo[disk$i.write_tb]}")"
        local wc="$Font_Green"
        if [[ -n $cap_b && -n $w_b ]]; then
          ((w_b > cap_b * 1000)) && wc="$Font_Yellow"
        fi
        nvme_parts+=("${wc}R/W:${diskinfo[disk$i.read_tb]}/${diskinfo[disk$i.write_tb]}$Font_Black")
        smartlen[$i]=$((smartlen[$i] - 10))
      fi
      if [[ -n ${diskinfo[disk$i.life]} ]]; then
        local life="${diskinfo[disk$i.life]:-0}"
        local lc="$Font_Green"
        if ((life < 30)); then
          lc="$Font_Red"
        elif ((life < 80)); then
          lc="$Font_Yellow"
        fi
        nvme_parts+=("$lc${sdisk[lf]}$life%$Font_Black")
        smartlen[$i]=$((smartlen[$i] - sdisk[llf] - 10))
      fi
      if [[ -n ${diskinfo[disk$i.spare]} ]]; then
        local spare="${diskinfo[disk$i.spare]:-0}"
        local sc="$Font_Green"
        if ((spare < 90)); then
          sc="$Font_Red"
        elif ((spare < 100)); then
          sc="$Font_Yellow"
        fi
        nvme_parts+=("$sc${sdisk[sp]}$spare%$Font_Black")
        smartlen[$i]=$((smartlen[$i] - sdisk[lsp] - 10))
      fi
      if ((${#nvme_parts[@]})); then
        smartline[$i]+="${nvme_parts[*]} "
      fi
    fi
    case "${diskinfo[disk$i.smart_pass]}" in
      PASSED)
        smartline[$i]+="$Back_Green$Font_White PASSED $Font_Suffix$Back_White"
        smartlen[$i]=$((smartlen[$i] - 19))
        ;;
      FAILED)
        smartline[$i]+="$Back_Red$Font_White FAILED $Font_Suffix$Back_White"
        smartlen[$i]=$((smartlen[$i] - 19))
        ;;
    esac
    smartline[$i]="${smartline[$i]%, }"
    smartlen[$i]=$((smartlen[$i] + $(echo -en "${smartline[$i]}" | wc -c) + 8))
    ((smartlen[$i] > diskmax)) && diskmax=$((smartlen[$i]))
  done
  local diskdiff=$(printf '%*s' "$((diskmax - disklen[f]))")
  echo -ne "\r$Font_Cyan${sdisk[disk]}$Font_Suffix$Back_White$Font_Black$Font_B$Font_U${diskline[f]}$Font_Suffix$Back_White$diskdiff$Font_Suffix\n"
  for ((i = 1; i <= diskinfo[count]; i++)); do
    [[ -z ${diskinfo[disk$i.capacity]} || -z ${diskinfo[disk$i.name]} || -z ${diskinfo[disk$i.type]} || -z ${diskinfo[disk$i.model]} ]] && continue
    if ((i == diskinfo[count])); then
      diskline[$i]="          $Font_B$Back_White$Font_Black ╚═ ${diskline[$i]}"
    else
      diskline[$i]="          $Font_B$Back_White$Font_Black ╠═ ${diskline[$i]}"
    fi
    diskdiff=$(printf '%*s' "$((diskmax - disklen[$i]))")
    echo -ne "\r${diskline[$i]}$diskdiff$Font_Suffix\n"
    diskdiff=$(printf '%*s' "$((diskmax - smartlen[$i]))")
    if [[ -n ${smartline[$i]} ]]; then
      if ((i == diskinfo[count])); then
        echo -ne "\r          $Font_B$Back_White$Font_Black     ╚═ ${smartline[$i]}$diskdiff$Font_Suffix\n"
      else
        echo -ne "\r          $Font_B$Back_White$Font_Black ║   ╚═ ${smartline[$i]}$diskdiff$Font_Suffix\n"
      fi
    fi
  done
  if [[ ${diskinfo[raid_count]:-0} -gt 0 ]]; then
    local r
    for ((r = 1; r <= diskinfo[raid_count]; r++)); do
      local rname rlevel rdevs rmount
      rname="${diskinfo[raid$r.name]}"
      rlevel="${diskinfo[raid$r.level]}"
      rdevs="${diskinfo[raid$r.devs]}"
      rmount="${diskinfo[raid$r.mount]}"
      [[ -n $rmount ]] && rmount="($rmount)" || rmount=""
      if ((r == 1)); then
        echo -ne "\r${Font_Cyan}RAID:     $Font_Green$rname -> $rlevel$rmount $rdevs$Font_Suffix\n"
      else
        echo -ne "\r          $Font_Green$rname -> $rlevel$rmount $rdevs$Font_Suffix\n"
      fi
    done
  fi
  if [[ $mode_disk -eq 0 && mode_verbose -eq 0 ]]; then
    if [[ -n ${diskinfo[fio.randread.4K_q1.bw]} ]]; then
      if [[ -n ${diskinfo[testdir]} ]]; then
        local extra=""
        if [[ -n ${diskinfo[testdev]} ]]; then
          extra="${diskinfo[testdev]}(${diskinfo[testdir]})"
          if [[ -n ${diskinfo[testdev_type]} ]]; then
            extra+=" -> ${diskinfo[testdev_type]}"
            [[ -n ${diskinfo[testdev_mount]} ]] && extra+="(${diskinfo[testdev_mount]})"
            [[ -n ${diskinfo[testdev_members]} ]] && extra+=" ${diskinfo[testdev_members]}"
          fi
        fi
        [[ -z $extra ]] && extra="${diskinfo[testdir]}"
        echo -ne "\r$Font_Cyan${sdisk[dir]}$Font_Green$extra$Font_Suffix\n"
      fi
      echo -ne "\r$Font_Cyan${sdisk[fio]}RND4K/Q1    IOPS||RND4K/Q32   IOPS||SEQ1M/Q1    IOPS||SEQ1M/Q8    IOPS$Font_Suffix\n"
      local c1 c2 c3 c4
      c1="$(fmt_fio_cell "${diskinfo[fio.randread.4K_q1.bw]}" "${diskinfo[fio.randread.4K_q1.iops]}" rnd4K_q1)"
      c2="$(fmt_fio_cell "${diskinfo[fio.randread.4K_q32.bw]}" "${diskinfo[fio.randread.4K_q32.iops]}" rnd4K_q32)"
      c3="$(fmt_fio_cell "${diskinfo[fio.read.1M_q1.bw]}" "${diskinfo[fio.read.1M_q1.iops]}" seq1M_q1)"
      c4="$(fmt_fio_cell "${diskinfo[fio.read.1M_q8.bw]}" "${diskinfo[fio.read.1M_q8.iops]}" seq1M_q8)"
      echo -ne "\r$Font_Cyan${sdisk[read]}$Font_Suffix$c1$Font_Cyan||$Font_Suffix$c2$Font_Cyan||$Font_Suffix$c3$Font_Cyan||$Font_Suffix$c4\n"
      c1="$(fmt_fio_cell "${diskinfo[fio.randwrite.4K_q1.bw]}" "${diskinfo[fio.randwrite.4K_q1.iops]}" rnd4K_q1)"
      c2="$(fmt_fio_cell "${diskinfo[fio.randwrite.4K_q32.bw]}" "${diskinfo[fio.randwrite.4K_q32.iops]}" rnd4K_q32)"
      c3="$(fmt_fio_cell "${diskinfo[fio.write.1M_q1.bw]}" "${diskinfo[fio.write.1M_q1.iops]}" seq1M_q1)"
      c4="$(fmt_fio_cell "${diskinfo[fio.write.1M_q8.bw]}" "${diskinfo[fio.write.1M_q8.iops]}" seq1M_q8)"
      echo -ne "\r$Font_Cyan${sdisk[write]}$Font_Suffix$c1$Font_Cyan||$Font_Suffix$c2$Font_Cyan||$Font_Suffix$c3$Font_Cyan||$Font_Suffix$c4\n"
    fi
  else
    if [[ -n ${diskinfo[fio.randread.4K_q1.bw]} ]]; then
      if [[ -n ${diskinfo[testdir]} ]]; then
        local extra=""
        if [[ -n ${diskinfo[testdev]} ]]; then
          extra="${diskinfo[testdev]}(${diskinfo[testdir]})"
          if [[ -n ${diskinfo[testdev_type]} ]]; then
            extra+=" -> ${diskinfo[testdev_type]}"
            [[ -n ${diskinfo[testdev_mount]} ]] && extra+="(${diskinfo[testdev_mount]})"
            [[ -n ${diskinfo[testdev_members]} ]] && extra+=" ${diskinfo[testdev_members]}"
          fi
        fi
        [[ -z $extra ]] && extra="${diskinfo[testdir]}"
        echo -ne "\r$Font_Cyan${sdisk[dir]}$Font_Green$extra$Font_Suffix\n"
      fi
      echo -ne "\r$Font_Cyan${sdisk[crystal]}RND4K/Q1    IOPS||RND4K/Q32   IOPS||SEQ1M/Q1    IOPS||SEQ1M/Q8    IOPS$Font_Suffix\n"
      local c1 c2 c3 c4
      c1="$(fmt_fio_cell "${diskinfo[fio.randread.4K_q1.bw]}" "${diskinfo[fio.randread.4K_q1.iops]}" rnd4K_q1)"
      c2="$(fmt_fio_cell "${diskinfo[fio.randread.4K_q32.bw]}" "${diskinfo[fio.randread.4K_q32.iops]}" rnd4K_q32)"
      c3="$(fmt_fio_cell "${diskinfo[fio.read.1M_q1.bw]}" "${diskinfo[fio.read.1M_q1.iops]}" seq1M_q1)"
      c4="$(fmt_fio_cell "${diskinfo[fio.read.1M_q8.bw]}" "${diskinfo[fio.read.1M_q8.iops]}" seq1M_q8)"
      echo -ne "\r$Font_Cyan${sdisk[read]}$Font_Suffix$c1$Font_Cyan||$Font_Suffix$c2$Font_Cyan||$Font_Suffix$c3$Font_Cyan||$Font_Suffix$c4\n"
      c1="$(fmt_fio_cell "${diskinfo[fio.randwrite.4K_q1.bw]}" "${diskinfo[fio.randwrite.4K_q1.iops]}" rnd4K_q1)"
      c2="$(fmt_fio_cell "${diskinfo[fio.randwrite.4K_q32.bw]}" "${diskinfo[fio.randwrite.4K_q32.iops]}" rnd4K_q32)"
      c3="$(fmt_fio_cell "${diskinfo[fio.write.1M_q1.bw]}" "${diskinfo[fio.write.1M_q1.iops]}" seq1M_q1)"
      c4="$(fmt_fio_cell "${diskinfo[fio.write.1M_q8.bw]}" "${diskinfo[fio.write.1M_q8.iops]}" seq1M_q8)"
      echo -ne "\r$Font_Cyan${sdisk[write]}$Font_Suffix$c1$Font_Cyan||$Font_Suffix$c2$Font_Cyan||$Font_Suffix$c3$Font_Cyan||$Font_Suffix$c4\n"
    fi
    if [[ -n ${diskinfo[fio.read.512B_q4.bw]} ]]; then
      echo -ne "\r$Font_Cyan${sdisk[atto]}READ                          IOPS||WRITE                         IOPS$Font_Suffix\n"
      local r w
      for bs in \
        512B 1K 2K 4K 8K 16K 32K 64K \
        128K 256K 512K 1M 2M 4M 8M 16M 32M 64M; do
        r="$(fmt_fio_cell_mode \
          "${diskinfo[fio.read.${bs}_q4.bw]}" \
          "${diskinfo[fio.read.${bs}_q4.iops]}" \
          "${bs}_q4")"
        w="$(fmt_fio_cell_mode \
          "${diskinfo[fio.write.${bs}_q4.bw]}" \
          "${diskinfo[fio.write.${bs}_q4.iops]}" \
          "${bs}_q4")"
        echo -ne "\r$Font_Cyan$(printf "%-10s" "$bs")$Font_Suffix$r$Font_Cyan||$Font_Suffix$w\n"
      done
    fi
  fi
}
show_mark() {
  [[ ${markinfo[total]:-0} == 0 ]] && return
  _center9() {
    local s="$1"
    local w=9
    local len=${#s}
    [[ -n $2 ]] && len=$2
    ((len >= w)) && {
      echo -n "$s"
      return
    }
    local pad=$(((w - len) / 2))
    local rest=$((w - len - pad))
    echo -n "$(printf "%*s" "$pad" "")$s$(printf "%*s" "$rest" "")"
  }
  local BOX="$Back_Cyan$Font_White$Font_B"
  local OP="$Font_Cyan$Font_B"
  local RST="$Font_Suffix"
  echo -ne "\r${smark[title]}\n"
  echo -ne "\r$Font_Cyan${smark[item]}"
  echo -ne "$(_center9 "${smark[total]}" "${smark[ltotal]}")"
  echo -ne "     "
  echo -ne "$(_center9 "CPU")"
  echo -ne "     "
  echo -ne "$(_center9 "GPU")"
  echo -ne "     "
  echo -ne "$(_center9 "${smark[mem]}" "${smark[lmem]}")"
  echo -ne "     "
  echo -ne "$(_center9 "${smark[disk]}" "${smark[ldisk]}")$RST\n"
  echo -ne "\r$Font_Cyan${smark[mark]}$RST"
  echo -ne "$BOX$(_center9 "${markinfo[total]:-N/A}")$RST"
  echo -ne "  $OP=$RST  "
  echo -ne "$BOX$(_center9 "${markinfo[cpu]:-N/A}")$RST"
  echo -ne "  $OP+$RST  "
  echo -ne "$BOX$(_center9 "${markinfo[gpu]:-N/A}")$RST"
  echo -ne "  $OP+$RST  "
  echo -ne "$BOX$(_center9 "${markinfo[mem]:-N/A}")$RST"
  echo -ne "  $OP+$RST  "
  echo -ne "$BOX$(_center9 "${markinfo[disk]:-N/A}")$RST\n"
}
show_tail() {
  echo -ne "\r$(printf '%80s' | tr ' ' '=')\n"
  echo -e ""
}
