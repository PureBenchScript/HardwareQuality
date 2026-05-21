fmt_bytes() {
  local v="$1"
  [[ -z $v || $v -le 0 ]] && return
  if command -v numfmt >/dev/null 2>&1; then
    numfmt --to=iec "$v"
  else
    awk -v b="$v" '
            BEGIN {
                split("B KB MB GB TB PB EB", u, " ")
                i=1
                while (b>=1024 && i<length(u)) {
                    b/=1024
                    i++
                }
                if (b>=10)
                    printf "%.0f%s", b, u[i]
                else
                    printf "%.1f%s", b, u[i]
            }
        '
  fi
}
fmt_rw() {
  local b="$1"
  [[ -z $b ]] && return
  awk -v b="$b" '
        BEGIN {
            # b <= 0 或非法，直接不输出
            if (b+0 <= 0) exit

            tb = 1024*1024*1024*1024
            gb = 1024*1024*1024

            if (b >= tb)
                printf "%dTB", int(b/tb + 0.5)
            else
                printf "%dGB", int(b/gb + 0.5)
        }
    '
}
parse_sata_rw() {
  local id="$1"
  local smart_all="$2"
  awk -v id="$id" '
        $1==id {
            name=$2
            raw=$NF
            unit=1
            # 尝试从名称中拆出单位（不使用 match 的 array）
            n=0; u=""
            # 只处理带 "_" 的情况
            if (index(name, "_") > 0) {
                split(name, p, "_")
                last=p[length(p)]
                # last 可能是 32MiB / 1GiB / 512KB
                num=""
                suf=""
                for (i=1; i<=length(last); i++) {
                    c=substr(last, i, 1)
                    if (c >= "0" && c <= "9")
                        num = num c
                    else {
                        suf = substr(last, i)
                        break
                    }
                }
                if (num != "" && suf != "") {
                    if (suf=="KB" || suf=="KiB") unit = num * 1024
                    else if (suf=="MB" || suf=="MiB") unit = num * 1024 * 1024
                    else if (suf=="GB" || suf=="GiB") unit = num * 1024 * 1024 * 1024
                }
            }
            print raw * unit
        }
    ' <<<"$smart_all"
}
get_md_mount() {
  local md="$1"
  local mp=""
  mp="$(findmnt -n -o TARGET "/dev/$md" 2>/dev/null)"
  [[ -n $mp ]] && {
    echo "$mp"
    return
  }
  mp="$(lsblk -o NAME,PKNAME,TYPE,MOUNTPOINT -r 2>/dev/null | awk -v md="$md" '$2==md && $4!="" {print $4}' | sort -u | paste -sd "," -)"
  [[ -n $mp ]] && echo "$mp"
}
get_disk() {
  local temp_info="$Font_Cyan$Font_B${sinfo[disk]}$Font_Suffix"
  ((ibar_step += 10))
  show_progress_bar "$temp_info" $((55 - ${sinfo[ldisk]})) &
  bar_pid="$!" && disown "$bar_pid"
  trap "kill_progress_bar" RETURN
  local total used avail p_used p_avail
  local name rota size_b type smart_out
  local idx=0
  read -r total used avail p_used p_avail < <(df -B1 -P 2>/dev/null | awk '
            BEGIN {
                skip["tmpfs"]
                skip["devtmpfs"]
                skip["udev"]
                skip["overlay"]
                skip["shm"]
                skip["cgroup"]
                skip["cgroup2"]
                skip["proc"]
                skip["sysfs"]
                skip["debugfs"]
                skip["tracefs"]
                skip["securityfs"]
                skip["pstore"]
                skip["autofs"]
                skip["mqueue"]
                skip["hugetlbfs"]
                skip["configfs"]
                skip["rpc_pipefs"]
                skip["binfmt_misc"]
            }
            NR > 1 {
                fs = $1
                # fuse.* 单独处理
                if (fs in skip || fs ~ /^fuse\./)
                    next
                size  = $2 + 0
                used  = $3 + 0
                avail = $4 + 0
            
                if (!(fs in seen)) {
                    seen[fs] = 1
                    T += size
                    U += used
                    A += avail
                }
            }
            END {
                if (T > 0)
                    printf "%.0f %.0f %.0f %d %d\n",
                           T, U, A,
                           int(U*100/T),
                           int(A*100/T)
            }
        ')
  if [[ -z $total || $total -le 0 ]]; then
    read -r total used avail p_used < <(df -B1 / 2>/dev/null | awk 'NR==2{print $2,$3,$4,int($3*100/$2)}')
    p_avail=$((100 - p_used))
  fi
  diskinfo[total]=$total
  diskinfo[used]=$used
  diskinfo[avail]=$avail
  diskinfo[p_used]=$p_used
  diskinfo[p_avail]=$p_avail
  while read -r name rota size_b; do
    ((idx++))
    local dev="/dev/$name"
    local show_name="$name"
    if [[ $name =~ ^(nvme[0-9]+)n[0-9]+$ ]]; then
      show_name="${BASH_REMATCH[1]}"
    fi
    diskinfo["disk$idx.name"]="$show_name"
    diskinfo["disk$idx.dev"]="$dev"
    if [[ $name == nvme* ]]; then
      type="NVMe"
    elif [[ $rota == "1" ]]; then
      type="HDD"
    else
      type="SSD"
    fi
    diskinfo["disk$idx.type"]="$type"
    smart_out=$(smartctl -i "$dev" 2>/dev/null)
    diskinfo["disk$idx.model"]=$(awk '
                /Device Model|Model Number/ {
                    line = $0
                    sub(/^.*:[[:space:]]*/, "", line)
                    n = split(line, a, /[[:space:]]+/)
                    if (n >= 2)
                        print a[1], a[2]
                            else
                        print line
                }
            ' <<<"$smart_out")
    diskinfo["disk$idx.serial"]=$(awk -F: '/Serial Number/{print $2}' <<<"$smart_out" | xargs)
    diskinfo["disk$idx.firmware"]=$(awk -F: '/Firmware Version/{print $2}' <<<"$smart_out" | xargs)
    if [[ $type == "NVMe" ]]; then
      diskinfo["disk$idx.capacity"]=$(sed -n 's/.*Total NVM Capacity:.*\[\(.*\)\].*/\1/p' <<<"$smart_out" | tr -d ' ')
    else
      diskinfo["disk$idx.capacity"]=$(sed -n 's/.*User Capacity:.*\[\(.*\)\].*/\1/p' <<<"$smart_out" | tr -d ' ')
    fi
    if [[ $type == "HDD" ]]; then
      diskinfo["disk$idx.rpm"]=$(sed -n 's/.*Rotation Rate:[[:space:]]*\([0-9]\+\).*/\1rpm/p' <<<"$smart_out")
    fi
    if [[ $type != "NVMe" ]]; then
      diskinfo["disk$idx.form"]=$(sed -n 's/.*Form Factor:[[:space:]]*\([0-9.]\+\)[[:space:]]*inches/\1"/p' <<< \
        "$smart_out")
    fi
    smart_all=$(smartctl -A "$dev" 2>/dev/null)
    smart_j=$(smartctl -H -j "$dev" 2>/dev/null)
    if grep -q '"passed":[[:space:]]*true' <<<"$smart_j"; then
      diskinfo["disk$idx.smart_pass"]="PASSED"
    elif grep -q '"passed":[[:space:]]*false' <<<"$smart_j"; then
      diskinfo["disk$idx.smart_pass"]="FAILED"
    fi
    diskinfo["disk$idx.pcycle"]=$(awk '$1==12{print $NF}' <<<"$smart_all")
    diskinfo["disk$idx.poh"]=$(awk '$1==9{print $NF}' <<<"$smart_all")
    diskinfo["disk$idx.temp"]=$(awk '
                ($1==190 || $1==194) {
                    for (i=NF; i>0; i--) {
                        if ($i ~ /^[0-9]+$/) {
                            print $i
                            exit
                        }
                    }
                }
            ' <<<"$smart_all")
    if [[ $type == "HDD" ]]; then
      for id in 1 5 187 196 197 198; do
        diskinfo["disk$idx.smart_$id"]=$(awk '$1=='"$id"'{print $NF}' <<<"$smart_all")
      done
    fi
    if [[ $type == "SSD" ]]; then
      diskinfo["disk$idx.write_raw"]=$(parse_sata_rw 241 "$smart_all")
      diskinfo["disk$idx.read_raw"]=$(parse_sata_rw 242 "$smart_all")
      diskinfo["disk$idx.life"]=$(awk '$1==169{print $NF}' <<<"$smart_all")
    fi
    if [[ $type == "NVMe" ]]; then
      diskinfo["disk$idx.pcycle"]=$(sed -n 's/.*Power Cycles:[[:space:]]*\([0-9,]\+\).*/\1/p' <<<"$smart_all" | tr -d ',')
      diskinfo["disk$idx.poh"]=$(sed -n 's/.*Power On Hours:[[:space:]]*\([0-9,]\+\).*/\1/p' <<<"$smart_all" | tr -d ',')
      diskinfo["disk$idx.temp"]=$(sed -n 's/.*Temperature:[[:space:]]*\([0-9]\+\)[[:space:]]*Celsius.*/\1/p' <<<"$smart_all")
      if [[ -z ${diskinfo[disk$idx.temp]} ]]; then
        diskinfo["disk$idx.temp"]=$(sed -n 's/.*Temperature Sensor 1:[[:space:]]*\([0-9]\+\)[[:space:]]*Celsius.*/\1/p' <<<"$smart_all")
      fi
      diskinfo["disk$idx.read_tb"]=$(sed -n 's/.*Data Units Read:.*\[\([^]]\+\)\].*/\1/p' <<<"$smart_all" | awk '
                    {
                        v=$1; u=$2
                        if (v+0 == v)
                            printf "%d%s", int(v+0.5), u
                    }
                ')
      diskinfo["disk$idx.write_tb"]=$(sed -n 's/.*Data Units Written:.*\[\([^]]\+\)\].*/\1/p' <<<"$smart_all" | awk '
                    {
                        v=$1; u=$2
                        if (v+0 == v)
                            printf "%d%s", int(v+0.5), u
                    }
                ')
      diskinfo["disk$idx.read_raw"]=$(sed -n 's/.*Data Units Read:[[:space:]]*\([0-9,]\+\).*/\1/p' <<<"$smart_all" | tr -d ',')
      diskinfo["disk$idx.write_raw"]=$(sed -n 's/.*Data Units Written:[[:space:]]*\([0-9,]\+\).*/\1/p' <<<"$smart_all" | tr -d ',')
      used=$(sed -n 's/.*Percentage Used:[[:space:]]*\([0-9]\+\)%.*/\1/p' <<<"$smart_all")
      if [[ -n $used ]]; then
        diskinfo["disk$idx.life"]=$((100 - used))
      fi
      diskinfo["disk$idx.spare"]=$(sed -n 's/.*Available Spare:[[:space:]]*\([0-9]\+\)%.*/\1/p' <<<"$smart_all")
    fi
  done < <(lsblk -dn -o NAME,ROTA,SIZE,TYPE -b | awk '$4=="disk" && $3>0 {print $1,$2,$3}')
  diskinfo[count]=$idx
  if [[ -z ${diskinfo[raid_count]} ]]; then
    local ridx=0
    if [[ -r /proc/mdstat ]]; then
      while read -r line; do
        if [[ $line =~ ^(md[0-9]+)[[:space:]]*:[[:space:]]*active[[:space:]]+([a-z0-9]+)[[:space:]]+(.*)$ ]]; then
          ((ridx++))
          local rname="${BASH_REMATCH[1]}"
          local rlevel="${BASH_REMATCH[2]}"
          local rdevs="${BASH_REMATCH[3]}"
          rlevel="${rlevel^^}"
          rdevs="$(awk '{for(i=1;i<=NF;i++) if ($i ~ /\[[0-9]+\]/) printf "%s ", $i}' <<<"$rdevs")"
          rdevs="${rdevs% }"
          diskinfo["raid$ridx.name"]="$rname"
          diskinfo["raid$ridx.level"]="$rlevel"
          diskinfo["raid$ridx.devs"]="$rdevs"
          diskinfo["raid$ridx.mount"]="$(get_md_mount "$rname")"
        fi
      done </proc/mdstat
    fi
    diskinfo[raid_count]="$ridx"
  fi
}
detect_testdev_type() {
  local dev="$1"
  dev="$(readlink -f "$dev" 2>/dev/null)"
  if [[ $dev == /dev/md* ]]; then
    local lvl
    lvl=$(awk -v md="$(basename "$dev")" '
                $1 == md {
                    for (i=1;i<=NF;i++)
                        if ($i ~ /^raid[0-9]+$/) {
                            print toupper($i)
                            exit
                        }
                }
            ' /proc/mdstat)
    [[ -n $lvl ]] && echo "$lvl" || echo "RAID"
    return
  fi
  if [[ $dev == /dev/mapper/* || $dev == /dev/dm-* ]]; then
    echo "LVM"
    return
  fi
  if lsblk -no TYPE "$dev" 2>/dev/null | grep -qE 'disk|part'; then
    echo "DISK"
    return
  fi
  echo ""
}
get_testdev_members_from_diskinfo() {
  local dev="$1"
  local i
  for ((i = 1; i <= diskinfo[raid_count]; i++)); do
    if [[ ${diskinfo[raid$i.name]} == "$dev" ]]; then
      echo "${diskinfo[raid$i.devs]}"
      return
    fi
  done
}
get_testdev_mount_from_diskinfo() {
  local dev="$1"
  local i
  for ((i = 1; i <= diskinfo[raid_count]; i++)); do
    if [[ ${diskinfo[raid$i.name]} == "$dev" ]]; then
      echo "${diskinfo[raid$i.mount]}"
      return
    fi
  done
}
mask_path() {
  local path="$1"
  local IFS='/'
  local out=""
  local part
  [[ $path == "/" ]] && {
    echo "/"
    return
  }
  for part in $path; do
    if [[ -z $part ]]; then
      out+="/"
      continue
    fi
    local len=${#part}
    if ((len <= 2)); then
      out+="$part/"
    else
      local stars
      stars=$(printf '%*s' $((len - 2)) '' | tr ' ' '*')
      out+="${part:0:1}$stars${part: -1}/"
    fi
  done
  echo "${out%/}"
}
fio_probe_size() {
  local tf="$1"
  local size="$2"
  local min_b="$3"
  while ((size >= min_b)); do
    fio --name=prealloc \
      --filename="$tf" \
      --rw=write \
      --bs=1M \
      --iodepth=1 \
      --numjobs=1 \
      --direct=1 \
      --size="$size" \
      --fallocate=posix \
      --overwrite=1 \
      --end_fsync=1 \
      --group_reporting >/dev/null 2>&1 && {
      echo "$size"
      return 0
    }
    rm -f "$tf"
    size=$((size / 2))
  done
  return 1
}
test_disk() {
  local fd4_open=0
  cleanup_local() {
    ((fd4_open)) && exec 4>&-
    [[ -n $PROG_BAR_PID ]] && kill "$PROG_BAR_PID" 2>/dev/null
    [[ -n $tf && -f $tf ]] && rm -f "$tf"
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
  local temp_info="$Font_Cyan$Font_B${sinfo[fio]}"
  ((ibar_step += 5))
  coproc PROG_BAR {
    show_progress_bar "$temp_info" $((55 - ${sinfo[lfio]})) 2
  }
  exec 4>&"${PROG_BAR[1]}"
  fd4_open=1
  command -v fio >/dev/null 2>&1 || return
  if [[ -z ${diskinfo[testdir]} ]]; then
    diskinfo[testdir]="$workdir"
    diskinfo[testdev]=$(df --output=source "$workdir" | awk 'NR==2')
    diskinfo[testdev_type]=$(detect_testdev_type "${diskinfo[testdev]}")
    diskinfo[testdev]="${diskinfo[testdev]#/dev/}"
    if [[ ${diskinfo[testdev_type]} == RAID* ]]; then
      diskinfo[testdev_members]=$(get_testdev_members_from_diskinfo "${diskinfo[testdev]}")
      diskinfo[testdev_mount]=$(get_testdev_mount_from_diskinfo "${diskinfo[testdev]}")
    fi
  fi
  [[ $fullinfo -eq 0 ]] && diskinfo[testdir]="$(mask_path "${diskinfo[testdir]}")"
  local min_b=$((256 * 1024 * 1024))
  local max_b=$((2 * 1024 * 1024 * 1024))
  local tf=""
  local i
  for i in {1..100}; do
    tf="$workdir/.hardware.sh_fio_test_$i.tmp"
    [[ ! -e $tf ]] && break
  done
  [[ -z $tf ]] && return
  local df_free
  df_free=$(df -B1 "$workdir" | awk 'NR==2{printf "%.0f", $4}')
  [[ $df_free =~ ^[0-9]+$ ]] || return
  ((df_free < min_b)) && return
  try_b=$((df_free * 7 / 10))
  ((try_b < min_b)) && try_b="$min_b"
  ((try_b > max_b)) && try_b="$max_b"
  echo "正在准备测试文件" >&4
  local size_b
  size_b=$(fio_probe_size "$tf" "$try_b" "$min_b") || return
  if [[ $mode_disk -eq 0 && mode_verbose -eq 0 ]]; then
    local tests=(
      "4K_q1   randread   4K   1"
      "4K_q32  randread   4K   32"
      "1M_q1   read       1M   1"
      "1M_q8   read       1M   8"
      "4K_q1   randwrite  4K   1"
      "4K_q32  randwrite  4K   32"
      "1M_q1   write      1M   1"
      "1M_q8   write      1M   8")
  else
    local tests=(
      "4K_q1   randread   4K   1"
      "4K_q32  randread   4K   32"
      "1M_q1   read       1M   1"
      "1M_q8   read       1M   8"
      "4K_q1   randwrite  4K   1"
      "4K_q32  randwrite  4K   32"
      "1M_q1   write      1M   1"
      "1M_q8   write      1M   8"
      "512B_q4   read   512B   4"
      "1K_q4     read   1K     4"
      "2K_q4     read   2K     4"
      "4K_q4     read   4K     4"
      "8K_q4     read   8K     4"
      "16K_q4    read   16K    4"
      "32K_q4    read   32K    4"
      "64K_q4    read   64K    4"
      "128K_q4   read   128K   4"
      "256K_q4   read   256K   4"
      "512K_q4   read   512K   4"
      "1M_q4     read   1M     4"
      "2M_q4     read   2M     4"
      "4M_q4     read   4M     4"
      "8M_q4     read   8M     4"
      "16M_q4    read   16M    4"
      "32M_q4    read   32M    4"
      "64M_q4    read   64M    4"
      "512B_q4   write  512B   4"
      "1K_q4     write  1K     4"
      "2K_q4     write  2K     4"
      "4K_q4     write  4K     4"
      "8K_q4     write  8K     4"
      "16K_q4    write  16K    4"
      "32K_q4    write  32K    4"
      "64K_q4    write  64K    4"
      "128K_q4   write  128K   4"
      "256K_q4   write  256K   4"
      "512K_q4   write  512K   4"
      "1M_q4     write  1M     4"
      "2M_q4     write  2M     4"
      "4M_q4     write  4M     4"
      "8M_q4     write  8M     4"
      "16M_q4    write  16M    4"
      "32M_q4    write  32M    4"
      "64M_q4    write  64M    4")
  fi
  local fio_base=(
    --filename="$tf"
    --ioengine=libaio
    --direct=1
    --numjobs=1
    --runtime=10
    --size="$size_b"
    --gtod_reduce=1
    --group_reporting
    --minimal)
  local t name rw bs q out bw_kb iops
  for t in "${tests[@]}"; do
    read -r name rw bs q <<<"$t"
    echo "$name $rw" >&4
    if [[ $rw == *read ]]; then
      out=$(fio \
        --name="$name" \
        --rw="$rw" \
        --bs="$bs" \
        --iodepth="$q" \
        --time_based \
        "${fio_base[@]}" 2>/dev/null)
    else
      out=$(fio \
        --name="$name" \
        --rw="$rw" \
        --bs="$bs" \
        --iodepth="$q" \
        --overwrite=1 \
        "${fio_base[@]}" 2>/dev/null)
    fi
    if [[ $rw == *read ]]; then
      bw_kb=$(awk -F';' '{print $7}' <<<"$out")
      iops=$(awk -F';' '{print $8}' <<<"$out")
    else
      bw_kb=$(awk -F';' '{print $48}' <<<"$out")
      iops=$(awk -F';' '{print $49}' <<<"$out")
    fi
    [[ -z $bw_kb || $bw_kb -le 0 ]] && continue
    diskinfo["fio.$rw.$name.bw"]="$bw_kb"
    diskinfo["fio.$rw.$name.iops"]="$iops"
  done
}
