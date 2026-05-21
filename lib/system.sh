detect_virt() {
  local dv_os dv_sdv dv_env1 _pn
  local dv_virt="physical-machine"
  dv_os="$(uname -s 2>/dev/null)"
  if [[ $dv_os == "Linux" ]]; then
    [[ -f /.dockerenv ]] && {
      echo "docker"
      return 0
    }
    [[ -f /run/.containerenv ]] && {
      echo "podman"
      return 0
    }
    if command -v systemd-detect-virt >/dev/null 2>&1; then
      dv_sdv="$(systemd-detect-virt 2>/dev/null)"
      case "$dv_sdv" in
        none | "") ;;
        *)
          echo "$dv_sdv"
          return 0
          ;;
      esac
    fi
    if [[ -r /proc/1/environ ]]; then
      dv_env1="$(tr '\0' '\n' </proc/1/environ 2>/dev/null)"
      case "$dv_env1" in
        *container=lxc*)
          echo "lxc"
          return 0
          ;;
        *container=lxd*)
          echo "lxd"
          return 0
          ;;
        *container=systemd-nspawn*)
          echo "systemd-nspawn"
          return 0
          ;;
      esac
    fi
    if grep -qw hypervisor /proc/cpuinfo 2>/dev/null; then
      if [[ -r /sys/devices/virtual/dmi/id/product_name ]]; then
        _pn="$(cat /sys/devices/virtual/dmi/id/product_name 2>/dev/null)"
        case "$_pn" in
          *VMware*)
            echo "vmware"
            return 0
            ;;
          *VirtualBox*)
            echo "oracle"
            return 0
            ;;
          *Parallels*)
            echo "parallels"
            return 0
            ;;
          *HVM*domU* | *Xen*)
            echo "xen"
            return 0
            ;;
          *Amazon*EC2*)
            echo "amazon"
            return 0
            ;;
          *Google*Compute*Engine*)
            echo "google"
            return 0
            ;;
          *KVM* | *Standard\ PC* | *Q35* | *i440FX*)
            echo "kvm"
            return 0
            ;;
          *Microsoft* | *Virtual\ Machine*)
            echo "microsoft"
            return 0
            ;;
          *BHYVE*)
            echo "bhve"
            return 0
            ;;
          *Bochs*)
            echo "bochs"
            return 0
            ;;
        esac
      fi
      echo "virtual-machine"
      return 0
    fi
    echo "$dv_virt"
    return 0
  fi
  if [[ $dv_os == "Darwin" ]]; then
    if sysctl -n kern.hv_vmm_present 2>/dev/null | grep -q '^1$'; then
      echo "virtual-machine"
    else
      echo "$dv_virt"
    fi
    return 0
  fi
  echo "unknown"
  return 0
}
classify_virt_kind() {
  case "$1" in
    docker | podman | lxc | lxd | systemd-nspawn | openvz | rkt | proot | pouch)
      echo "container"
      ;;
    kvm | qemu | vmware | wsl | microsoft | xen | oracle | parallels | bhve | bochs | amazon | google | virtual-machine)
      echo "virtual-machine"
      ;;
    physical-machine)
      echo "physical-machine"
      ;;
    *) echo "unknown" ;;
  esac
}
get_virt() {
  local temp_info="$Font_Cyan$Font_B${sinfo[virt]}$Font_Suffix"
  ((ibar_step += 1))
  show_progress_bar "$temp_info" $((55 - ${sinfo[lvirt]})) &
  bar_pid="$!" && disown "$bar_pid"
  trap "kill_progress_bar" RETURN
  osinfo[virt]="$(detect_virt)"
  osinfo[virt_kind]="$(classify_virt_kind "${osinfo[virt]}")"
}
calc_uptime() {
  local total_sec
  total_sec="$(awk '{print int($1)}' /proc/uptime 2>/dev/null)"
  [[ -z $total_sec ]] && total_sec=0
  osinfo[d]=$((total_sec / 86400))
  osinfo[h]=$(((total_sec % 86400) / 3600))
  osinfo[m]=$(((total_sec % 3600) / 60))
}
colorize_load() {
  local lv="$1"
  local cores="$2"
  awk -v l="$lv" -v c="$cores" \
    -v R="$Font_Red" -v Y="$Font_Yellow" -v G="$Font_Green" -v S="$Font_Suffix" '
    BEGIN {
        if (l < c)
            printf "%s%.2f%s", G, l, S
        else if (l < 2*c)
            printf "%s%.2f%s", Y, l, S
        else
            printf "%s%.2f%s", R, l, S
    }'
}
get_os() {
  local temp_info="$Font_Cyan$Font_B${sinfo[os]}$Font_Suffix"
  ((ibar_step += 2))
  show_progress_bar "$temp_info" $((55 - ${sinfo[los]})) &
  bar_pid="$!" && disown "$bar_pid"
  trap "kill_progress_bar" RETURN
  osinfo[os]="$(grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2 | tr -d '"')"
  osinfo[kernel]="$(uname -r)"
  osinfo[arch]="$(uname -m)"
  calc_uptime
  read osinfo[load1] osinfo[load5] osinfo[load15] <<<"$(uptime | awk -F'load average:' '{gsub(/^[[:space:]]+/, "", $2); gsub(/,/, "", $2); print $2}')"
  local cpu_cores="$(getconf _NPROCESSORS_ONLN 2>/dev/null)"
  [[ -z $cpu_cores || ! $cpu_cores =~ ^[0-9]+$ ]] && cpu_cores=1
  sos[load1]="$(colorize_load "${osinfo[load1]}" "$cpu_cores")"
  sos[load5]="$(colorize_load "${osinfo[load5]}" "$cpu_cores")"
  sos[load15]="$(colorize_load "${osinfo[load15]}" "$cpu_cores")"
  if [[ -z ${osinfo[user]} ]]; then
    local tmpuc=""
    if command -v loginctl >/dev/null 2>&1; then
      tmpuc="$(loginctl list-users 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')"
      [[ $tmpuc -gt 0 ]] && osinfo[user]="$tmpuc"
    elif [[ "$(uname -s)" == "Darwin" ]]; then
      tmpuc="$(stat -f '%Su' /dev/console 2>/dev/null | wc -l | tr -d ' ')"
      [[ $tmpuc -gt 0 ]] && osinfo[user]="$tmpuc"
    else
      tmpuc="$(who 2>/dev/null | wc -l | tr -d ' ')"
      [[ $tmpuc -gt 0 ]] && osinfo[user]="$tmpuc"
    fi
  fi
  [[ -z ${osinfo[proc]} ]] && osinfo[proc]=$(ps -e 2>/dev/null | wc -l | tr -d ' ')
  [[ ${osinfo[proc]} -gt 0 ]] && osinfo[proc]=$((osinfo[proc] - 1))
  if [[ -z ${osinfo[svcr]} && -z ${osinfo[svct]} ]]; then
    if [[ ${osinfo[virt]} == "docker" || ${osinfo[virt]} == "podman" ]] && [[ "$(ps -p 1 -o comm= 2>/dev/null)" != "systemd" ]]; then
      osinfo[svcr]=""
      osinfo[svct]=""
    elif command -v systemctl >/dev/null 2>&1; then
      osinfo[svcr]=$(systemctl list-units --type=service --state=running 2>/dev/null | grep '\.service' | wc -l | tr -d ' ')
      osinfo[svct]=$(systemctl list-unit-files --type=service 2>/dev/null | grep '\.service' | wc -l | tr -d ' ')
    elif command -v rc-service >/dev/null 2>&1; then
      osinfo[svcr]=$(rc-service -r 2>/dev/null | wc -l | tr -d ' ')
      osinfo[svct]=$(rc-service -l 2>/dev/null | wc -l | tr -d ' ')
    elif [[ "$(uname -s)" == "Darwin" ]] && command -v launchctl >/dev/null 2>&1; then
      osinfo[svcr]=$(launchctl list 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')
      osinfo[svct]="${osinfo[svcr]}"
    else
      osinfo[svcr]=""
      osinfo[svct]=""
    fi
  fi
  local osloc=""
  if command -v localectl >/dev/null 2>&1; then
    osloc="$(timeout 2 localectl status 2>/dev/null | awk -F= '/System Locale/ {print $2}' | head -n1)"
  fi
  if [[ -z $osloc && -r /etc/locale.conf ]]; then
    osloc="$(grep -E '^(LANG|LC_CTYPE)=' /etc/locale.conf | head -n1 | cut -d= -f2)"
  fi
  if [[ -z $osloc ]]; then
    osloc="$(locale 2>/dev/null | awk -F= '/^LANG=/ {print $2}')"
  fi
  osloc="${osloc%\"}"
  osloc="${osloc#\"}"
  if [[ -z $osloc || $osloc == "C" || $osloc == "POSIX" ]]; then
    osinfo[lang]="C"
    osinfo[charset]="UTF-8"
  else
    osinfo[lang]="${osloc%%.*}"
    osinfo[charset]="${osloc#*.}"
    [[ ${osinfo[charset]} == "$osloc" ]] && osinfo[charset]="UTF-8"
  fi
  osinfo[tz]=""
  if command -v timedatectl >/dev/null 2>&1; then
    local tmptz="$(timeout 2 timedatectl show -p Timezone --value 2>/dev/null)"
    if [[ -n $tmptz ]]; then
      osinfo[tz]="$tmptz "
    fi
  fi
  if [[ -z ${osinfo[tz]} && -r /etc/timezone ]]; then
    osinfo[tz]="$(cat /etc/timezone) "
  fi
  if [[ -z ${osinfo[tz]} && -L /etc/localtime ]]; then
    osinfo[tz]="$(readlink /etc/localtime | sed 's|.*/zoneinfo/||') "
  fi
  [[ ${osinfo[tz]} == "UTC " ]] && true
  osinfo[tz_abbr]="$(date +%Z 2>/dev/null)"
  osinfo[tz_offset]="$(date +%z 2>/dev/null)"
}
get_mb() {
  local temp_info="$Font_Cyan$Font_B${sinfo[mb]}$Font_Suffix"
  ((ibar_step += 2))
  show_progress_bar "$temp_info" $((55 - ${sinfo[lmb]})) &
  bar_pid="$!" && disown "$bar_pid"
  trap "kill_progress_bar" RETURN
  mbinfo[os]="$(uname -s)"
  if [[ ${mbinfo[os]} == "Linux" || ${mbinfo[os]} =~ BSD ]]; then
    if command -v dmidecode >/dev/null 2>&1 && [[ $EUID -eq 0 ]]; then
      mbinfo[board_vendor]="$(dmidecode -s baseboard-manufacturer 2>/dev/null)"
      mbinfo[board_name]="$(dmidecode -s baseboard-product-name 2>/dev/null)"
      mbinfo[board_version]="$(dmidecode -s baseboard-version 2>/dev/null)"
      mbinfo[board_serial]="$(dmidecode -s baseboard-serial-number 2>/dev/null)"
      mbinfo[bios_vendor]="$(dmidecode -s bios-vendor 2>/dev/null)"
      mbinfo[bios_version]="$(dmidecode -s bios-version 2>/dev/null)"
    fi
    SYSFS="/sys/class/dmi/id"
    if [[ -d $SYSFS ]]; then
      [[ -z ${mbinfo[board_vendor]} ]] && mbinfo[board_vendor]="$(cat $SYSFS/board_vendor 2>/dev/null)"
      [[ -z ${mbinfo[board_name]} ]] && mbinfo[board_name]="$(cat $SYSFS/board_name 2>/dev/null)"
      [[ -z ${mbinfo[board_version]} ]] && mbinfo[board_version]="$(cat $SYSFS/board_version 2>/dev/null)"
      [[ -z ${mbinfo[board_serial]} ]] && mbinfo[board_serial]="$(cat $SYSFS/board_serial 2>/dev/null)"
      [[ -z ${mbinfo[bios_vendor]} ]] && mbinfo[bios_vendor]="$(cat $SYSFS/bios_vendor 2>/dev/null)"
      [[ -z ${mbinfo[bios_version]} ]] && mbinfo[bios_version]="$(cat $SYSFS/bios_version 2>/dev/null)"
    fi
  elif [[ ${mbinfo[os]} == "Darwin" ]]; then
    SP="$(system_profiler SPHardwareDataType 2>/dev/null)"
    mbinfo[board_vendor]="Apple Inc."
    mbinfo[board_name]="$(echo "$SP" | awk -F": " '/Model Identifier/ {print $2}')"
    mbinfo[bios_version]="$(echo "$SP" | awk -F": " '/Boot ROM Version/ {print $2}')"
    mbinfo[bios_vendor]="Apple Boot ROM"
    mbinfo[board_version]=""
  fi
  if command -v lspci >/dev/null 2>&1; then
    mbinfo[pci_root]="$(lspci | grep -Ei 'Host bridge|Root Complex' | head -n1 | sed -E 's/^[^:]*:[^:]*:[[:space:]]*//; s/[[:space:]]*\(rev [^)]+\)//' | sed "s/Advanced Micro Devices, Inc. //g" | sed "s/Corporation //g")"
    mbinfo[pch_device]="$(lspci | grep -Ei 'ISA bridge|LPC Controller|SMBus|FCH|PCH' | head -n1 | sed -E 's/^[^:]*:[^:]*:[[:space:]]*//; s/[[:space:]]*\(rev [^)]+\)//' | sed "s/Advanced Micro Devices, Inc. //g" | sed "s/Corporation //g")"
    mbinfo[audio_devices]="$(lspci | grep -E '^[0-9a-fA-F:.]+[[:space:]]+Audio' | sed -E 's/^[^:]*:[^:]*:[[:space:]]*//; s/[[:space:]]*\(rev [^)]+\)//' | sed "s/Advanced Micro Devices, Inc. //g" | sed "s/Corporation //g" | sed "s/ Series//g")"
    mbinfo[net_devices]="$(lspci | grep -E '^[0-9a-fA-F:.]+[[:space:]]+(Ethernet|Network)' | sed -E 's/^[^:]*:[^:]*:[[:space:]]*//; s/[[:space:]]*\(rev [^)]+\)//' | sed "s/Advanced Micro Devices, Inc. //g" | sed "s/Corporation //g" | sed "s/Corporation //g" | sed "s/ Series//g")"
  fi
  mbinfo[board_version]="$(echo "${mbinfo[board_version]}" | sed -E 's/[[:space:]]*default[[:space:]]+string[[:space:]]*//Ig; s/^[[:space:]]+|[[:space:]]+$//g')"
  mbinfo[board_serial]="$(echo "${mbinfo[board_serial]}" | sed -E 's/[[:space:]]*default[[:space:]]+string[[:space:]]*//Ig; s/^[[:space:]]+|[[:space:]]+$//g')"
}
