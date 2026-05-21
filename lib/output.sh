save_json() {
  _hwjson="$hwjson"
  hwjson="$(jq \
    --arg ip "${IP:-null}" \
    --arg ip_hide "${IPhide:-null}" \
    --arg cmd "${shead[bash]:-null}" \
    --arg git "${shead[git]:-null}" \
    --arg time "${shead[time_raw]:-null}" \
    --arg ver "${script_version:-null}" \
    --argjson fullinfo "${fullinfo:-0}" \
    '
      .Head = {
            IP: (
              if $fullinfo == 1
              then $ip
              else $ip_hide
              end
            ),
            Command: $cmd,
            GitHub:  $git,
            Time:    $time,
            Version: $ver
      }
    ' <<<"$_hwjson")"
  _hwjson="$hwjson"
  hwjson="$(jq \
    --arg os_name "${osinfo[os]:-}" \
    --arg kernel "${osinfo[kernel]:-}" \
    --arg arch "${osinfo[arch]:-}" \
    --arg uptime "${osinfo[uptime]:-}" \
    --arg virt_type "${osinfo[virt]:-}" \
    --arg virt_kind "${osinfo[virt_kind]:-}" \
    --arg load1 "${osinfo[load1]:-}" \
    --arg load5 "${osinfo[load5]:-}" \
    --arg load15 "${osinfo[load15]:-}" \
    --arg users_online "${osinfo[user]:-}" \
    --arg proc_total "${osinfo[proc]:-}" \
    --arg svcr "${osinfo[svcr]:-}" \
    --arg svct "${osinfo[svct]:-}" \
    --arg lang "${osinfo[lang]:-}" \
    --arg charset "${osinfo[charset]:-}" \
    --arg tz_name "${osinfo[tz]:-}" \
    --arg tz_abbr "${osinfo[tz_abbr]:-}" \
    --arg tz_offset "${osinfo[tz_offset]:-}" \
    '
    .OS = {
      name:          ($os_name        // ""),
      kernel:        ($kernel         // ""),
      architecture:  ($arch           // ""),
      uptime:        ($uptime         // ""),
      virtualization: {
        type: ($virt_type // ""),
        kind: ($virt_kind // "")
      },
      load_average: {
        load_1:  ($load1  // ""),
        load_5:  ($load5  // ""),
        load_15: ($load15 // "")
      },
      users: {
        online: ($users_online // "")
      },
      processes: {
        total: ($proc_total // "")
      },
      services: {
        running: ($svcr // ""),
        total:   ($svct // "")
      },
      locale: {
        language: ($lang    // ""),
        charset:  ($charset // "")
      },
      timezone: {
        name:   ($tz_name   // ""),
        abbr:   ($tz_abbr   // ""),
        offset: ($tz_offset // "")
      }
    }
    ' <<<"$_hwjson")"
  _hwjson="$hwjson"
  hwjson="$(jq \
    --arg os "${mbinfo[os]:-}" \
    --arg board_vendor "${mbinfo[board_vendor]:-}" \
    --arg board_name "${mbinfo[board_name]:-}" \
    --arg board_version "${mbinfo[board_version]:-}" \
    --arg board_serial "${mbinfo[board_serial]:-}" \
    --arg bios_vendor "${mbinfo[bios_vendor]:-}" \
    --arg bios_version "${mbinfo[bios_version]:-}" \
    --arg pci_root "${mbinfo[pci_root]:-}" \
    --arg pch_device "${mbinfo[pch_device]:-}" \
    --arg audio_raw "${mbinfo[audio_devices]:-}" \
    --arg net_raw "${mbinfo[net_devices]:-}" \
    '
    # ---------- helper: newline → array ----------
    def split_lines($s):
      if ($s | length) > 0 then
        ($s | split("\n") | map(select(length > 0)))
      else
        []
      end;
    .Motherboard = {
      board: {
        vendor:  ($board_vendor  // ""),
        name:    ($board_name    // ""),
        version: ($board_version // ""),
        serial:  ($board_serial  // "")
      },
      bios: {
        vendor:  ($bios_vendor  // ""),
        version: ($bios_version // "")
      },
      chipset: {
        pci_root: ($pci_root   // ""),
        pch:      ($pch_device // "")
      },
      devices: {
        audio:   split_lines($audio_raw),
        network: split_lines($net_raw)
      },
      platform: {
        os: ($os // "")
      }
    }
    ' <<<"$_hwjson")"
  cpu_packages_json="[]"
  for ((i = 0; i < cpuinfo[temp_count]; i++)); do
    min="${cpuinfo[temp${i}_min]:-}"
    max="${cpuinfo[temp${i}_max]:-}"
    if [[ $min =~ ^[0-9]+$ || $max =~ ^[0-9]+$ ]]; then
      cpu_packages_json="$(jq -n \
        --argjson arr "$cpu_packages_json" \
        --arg id "$i" \
        --arg min "$min" \
        --arg max "$max" \
        '
              $arr + [{
                id: ($id | tonumber),
                min: ($min | tonumber?),
                max: ($max | tonumber?)
              }]
              ')"
    fi
  done
  gb_detail_json='{
      "single": { "groups": {}, "items": {} },
      "multi":  { "groups": {}, "items": {} }
    }'
  for k in "${!cpuinfo[@]}"; do
    [[ $k != gb.* ]] && continue
    IFS='.' read -r _ mode kind name sub <<<"$k"
    case "$mode" in
      s) mode_json="single" ;;
      m) mode_json="multi" ;;
      *) continue ;;
    esac
    case "$kind" in
      g)
        gb_detail_json="$(jq \
          --arg mode "$mode_json" \
          --arg name "$name" \
          --arg v "${cpuinfo[$k]}" \
          '
                    .[$mode].groups[$name] = ($v | tonumber?)
                    ' <<<"$gb_detail_json")"
        ;;
      i) if
        [[ -z $sub ]]
      then
        gb_detail_json="$(jq \
          --arg mode "$mode_json" \
          --arg name "$name" \
          --arg v "${cpuinfo[$k]}" \
          '
                        .[$mode].items[$name].score = ($v | tonumber?)
                        ' <<<"$gb_detail_json")"
      elif [[ $sub == "desc" ]]; then
        gb_detail_json="$(jq \
          --arg mode "$mode_json" \
          --arg name "$name" \
          --arg v "${cpuinfo[$k]}" \
          '
                        .[$mode].items[$name].desc = $v
                        ' <<<"$gb_detail_json")"
      elif [[ $sub == "pct" ]]; then
        gb_detail_json="$(jq \
          --arg mode "$mode_json" \
          --arg name "$name" \
          --arg v "${cpuinfo[$k]}" \
          '
                        .[$mode].items[$name].pct = ($v | tonumber?)
                        ' <<<"$gb_detail_json")"
      fi ;;
    esac
  done
  _hwjson="$hwjson"
  hwjson="$(jq \
    --argjson packages "$cpu_packages_json" \
    --arg arch "${cpuinfo[arch]:-}" \
    --arg model "${cpuinfo[name]:-}" \
    --arg op_mode "${cpuinfo[op_mode]:-}" \
    --arg family "${cpuinfo[family]:-}" \
    --arg stepping "${cpuinfo[stepping]:-}" \
    --arg sockets "${cpuinfo[sockets]:-}" \
    --arg cores_ps "${cpuinfo[cores_per_socket]:-}" \
    --arg tpc "${cpuinfo[threads_per_core]:-}" \
    --arg cores "${cpuinfo[cores]:-}" \
    --arg threads "${cpuinfo[threads]:-}" \
    --arg cg_threads "${cpuinfo[cg_threads]:-}" \
    --arg mhz_cur "${cpuinfo[mhz]:-}" \
    --arg mhz_min "${cpuinfo[min_mhz]:-}" \
    --arg mhz_max "${cpuinfo[max_mhz]:-}" \
    --arg usage "${cpuinfo[usage]:-}" \
    --arg l1d "${cpuinfo[L1d]:-}" \
    --arg l1i "${cpuinfo[L1i]:-}" \
    --arg l2 "${cpuinfo[L2]:-}" \
    --arg l3 "${cpuinfo[L3]:-}" \
    --arg cache_total "${cpuinfo[cache_total]:-}" \
    --arg cache_fb "${cpuinfo[cache_fallback]:-}" \
    --arg vt "${cpuinfo[vt]:-}" \
    --arg aes "${cpuinfo[aes]:-}" \
    --arg avx2 "${cpuinfo[avx2]:-}" \
    --arg bmi "${cpuinfo[bmi]:-}" \
    --arg ept "${cpuinfo[ept]:-}" \
    --arg neon "${cpuinfo[neon]:-}" \
    --arg sve "${cpuinfo[sve]:-}" \
    --arg atomics "${cpuinfo[atomics]:-}" \
    --arg sb_single "${cpuinfo[sysbench_single]:-}" \
    --arg sb_multi "${cpuinfo[sysbench_multi]:-}" \
    --arg gb_url "${cpuinfo[url]:-}" \
    --arg gb_single "${cpuinfo[geekbench_single]:-}" \
    --arg gb_multi "${cpuinfo[geekbench_multi]:-}" \
    --argjson gb_detail "$gb_detail_json" \
    --arg temp_cnt "${cpuinfo[temp_count]:-}" \
    --arg temp_min "${cpuinfo[temp_min]:-}" \
    --arg temp_max "${cpuinfo[temp_max]:-}" \
    --arg flags_raw "${cpuinfo[flags]:-}" \
    '
    ########################################
    # helpers (NULL SAFE)
    ########################################
    def num($v):
      if ($v // "" | tostring | test("^[0-9]+(\\.[0-9]+)?$"))
      then ($v | tonumber)
      else null
      end;
    def bool($v):
      ($v == "1");
    def split_flags($s):
      if ($s | length) > 0 then
        ($s | split(" ") | map(select(length > 0)))
      else
        []
      end;
    ########################################
    # CPU
    ########################################
    .CPU = {
      architecture: $arch,
      model:        $model,
      op_mode:      $op_mode,
      family:       $family,
      stepping:     $stepping,
      topology: {
        sockets:           num($sockets),
        cores_per_socket:  num($cores_ps),
        threads_per_core:  num($tpc),
        cores:             num($cores),
        threads:           num($threads),
        cgroup_threads:    num($cg_threads)
      },
      frequency_mhz: {
        current: num($mhz_cur),
        min:     num($mhz_min),
        max:     num($mhz_max)
      },
      usage_percent: num($usage),
      cache: {
        l1d:            $l1d,
        l1i:            $l1i,
        l2:             $l2,
        l3:             $l3,
        total_fallback: $cache_total,
        fallback_used:  ($cache_fb == "1")
      },
      features: {
        virtualization: bool($vt),
        aes:            bool($aes),
        avx2:           bool($avx2),
        bmi:            bool($bmi),
        ept:            bool($ept),
        neon:           bool($neon),
        sve:            bool($sve),
        atomics:        bool($atomics)
      },
      benchmarks: {
        sysbench: {
          single: num($sb_single),
          multi:  num($sb_multi)
        },
      geekbench5: {
        url:    $gb_url,
        single: num($gb_single),
        multi:  num($gb_multi),
        detail: $gb_detail
      }
      },
      temperature: {
        packages_detected: num($temp_cnt),
        min:               num($temp_min),
        max:               num($temp_max),
        packages:          $packages
      },
      flags: split_flags($flags_raw)
    }
    ' <<<"$_hwjson")"
  gpu_devices_json="[]"
  gpu_dgpu_ids=()
  for ((i = 0; i < gpuinfo[count]; i++)); do
    type="integrated"
    if [[ ${gpuinfo[item$i.type]} == "1" ]]; then
      type="discrete"
      gpu_dgpu_ids+=("$i")
    fi
    gpu_devices_json="$(jq -n \
      --argjson arr "$gpu_devices_json" \
      --arg id "$i" \
      --arg type "$type" \
      --arg vendor "${gpuinfo[item$i.vendor]:-}" \
      --arg name "${gpuinfo[item$i.name]:-}" \
      --arg vram "${gpuinfo[item$i.vram_gb]:-}" \
      --arg freq "${gpuinfo[item$i.freq_max]:-}" \
      '
          $arr + [{
            id: ($id|tonumber),
            type: $type,
            vendor: $vendor,
            name: $name,
            vram_gb: (if ($vram|test("^[0-9]+$")) then ($vram|tonumber) else null end),
            max_frequency_mhz: (if ($freq|test("^[0-9]+$")) then ($freq|tonumber) else null end)
          }]
          ')"
  done
  gpu_temps_json="[]"
  for ((i = 0; i < gpuinfo[temp_count]; i++)); do
    min="${gpuinfo[temp${i}_min]:-}"
    max="${gpuinfo[temp${i}_max]:-}"
    [[ $min =~ ^[0-9]+$ || $max =~ ^[0-9]+$ ]] || continue
    gpu_id="${gpu_dgpu_ids[$i]}"
    [[ -n $gpu_id ]] || continue
    gpu_temps_json="$(jq -n \
      --argjson arr "$gpu_temps_json" \
      --arg id "$gpu_id" \
      --arg min "$min" \
      --arg max "$max" \
      '
          $arr + [{
            id: ($id|tonumber),
            min: ($min|tonumber?),
            max: ($max|tonumber?)
          }]
          ')"
  done
  gpu_gb_detail_json="{}"
  for k in "${!gpuinfo[@]}"; do
    [[ $k != gb.* ]] && continue
    rest="${k#gb.}"
    name="${rest%%.*}"
    sub="${rest#*.}"
    [[ $sub == "$rest" ]] && sub="score"
    case "$sub" in
      score)
        gpu_gb_detail_json="$(jq --arg name "$name" \
          --arg v "${gpuinfo[$k]}" \
          '
                     .[$name].score = ($v | tonumber?)
                     ' <<<"$gpu_gb_detail_json")"
        ;;
      desc)
        gpu_gb_detail_json="$(jq --arg name "$name" \
          --arg v "${gpuinfo[$k]}" \
          '
                     .[$name].desc = $v
                     ' <<<"$gpu_gb_detail_json")"
        ;;
      pct) gpu_gb_detail_json="$(jq --arg name "$name" \
        --arg v "${gpuinfo[$k]}" \
        '
                     .[$name].pct = ($v | tonumber?)
                     ' <<<"$gpu_gb_detail_json")" ;;
    esac
  done
  _hwjson="$hwjson"
  hwjson="$(jq \
    --argjson devices "$gpu_devices_json" \
    --argjson temps "$gpu_temps_json" \
    --arg count "${gpuinfo[count]:-0}" \
    --arg has_dgpu "${gpuinfo[has_dgpu]:-0}" \
    --arg driver "${gpuinfo[driver]:-0}" \
    --arg opencl "${gpuinfo[opencl]:-0}" \
    --arg cuda "${gpuinfo[cuda]:-0}" \
    --arg gb_url "${gpuinfo[url]:-}" \
    --arg gb_score "${gpuinfo[geekbench]:-}" \
    --argjson gb_detail "$gpu_gb_detail_json" \
    --arg gb_api "${gpuinfo[gb_type]:-}" \
    --arg temp_min "${gpuinfo[temp_min]:-}" \
    --arg temp_max "${gpuinfo[temp_max]:-}" \
    '
    def num($v):
      if ($v // "" | tostring | test("^[0-9]+$")) then $v|tonumber else null end;
    def bool($v): ($v == "1");
    .GPU = {
      summary: {
        count:         num($count),
        has_dgpu:      bool($has_dgpu),
        driver_loaded: bool($driver),
        opencl:        bool($opencl),
        cuda:          bool($cuda)
      },
      devices: $devices,
      benchmarks: {
        geekbench5: {
          url:    $gb_url,
          score:  num($gb_score),
          api:    $gb_api,
          detail: $gb_detail
        }
      },
      temperature: {
        devices_detected: ($temps | length),
        min: num($temp_min),
        max: num($temp_max),
        devices: $temps
      }
    }
    ' <<<"$_hwjson")"
  mem_devices_json="[]"
  for ((i = 0; i < ${meminfo[count]:-0}; i++)); do
    mem_devices_json="$(jq -n \
      --argjson arr "$mem_devices_json" \
      --arg id "$i" \
      --arg slot "${meminfo[mem$i.slot]:-}" \
      --arg size "${meminfo[mem$i.size]:-}" \
      --arg type "${meminfo[mem$i.type]:-}" \
      --arg speed "${meminfo[mem$i.speed]:-}" \
      --arg vendor "${meminfo[mem$i.vendor]:-}" \
      --arg serial "${meminfo[mem$i.serial]:-}" \
      --arg part "${meminfo[mem$i.part]:-}" \
      '
          $arr + [{
            id: ($id|tonumber),
            slot: $slot,
            size: $size,                # 原样字符串：如 "16GB"
            type: $type,
            speed_mhz: ($speed|tonumber?),
            vendor: $vendor,
            serial: $serial,
            part_number: $part
          }]
          ')"
  done
  _hwjson="$hwjson"
  hwjson="$(jq \
    --argjson devices "$mem_devices_json" \
    --arg mem_channels "${meminfo[mem_channels]:-}" \
    --arg mem_total "${meminfo[total]:-}" \
    --arg mem_used "${meminfo[used]:-}" \
    --arg mem_avail "${meminfo[avail]:-}" \
    --arg mem_used_pct "${meminfo[mem_used_pct]:-}" \
    --arg mem_avail_pct "${meminfo[mem_avail_pct]:-}" \
    --arg swap_total "${meminfo[swap_total]:-}" \
    --arg swap_used "${meminfo[swap_used]:-}" \
    --arg swap_avail "${meminfo[swap_avail]:-}" \
    --arg swap_used_pct "${meminfo[swap_used_pct]:-}" \
    --arg swap_avail_pct "${meminfo[swap_avail_pct]:-}" \
    --arg balloon "${meminfo[balloon]:-}" \
    --arg ksm "${meminfo[ksm]:-}" \
    --arg neighbor "${meminfo[neighbor]:-}" \
    --arg mem_read "${meminfo[read]:-}" \
    --arg mem_write "${meminfo[write]:-}" \
    --arg mem_lat "${meminfo[lat]:-}" \
    '
    ########################################
    # helpers
    ########################################
    def num($v):
      if ($v // "" | tostring | test("^[0-9]+(\\.[0-9]+)?$"))
      then ($v | tonumber)
      else null
      end;
    def bool($v):
      ($v == "1");
    ########################################
    # Memory
    ########################################
    .Memory = {
      channels:        num($mem_channels),
      summary: {
        total:         $mem_total,
        used:          $mem_used,
        available:     $mem_avail,
        used_percent:  num($mem_used_pct),
        avail_percent: num($mem_avail_pct)
      },
      swap: {
        total:         $swap_total,
        used:          $swap_used,
        available:     $swap_avail,
        used_percent:  num($swap_used_pct),
        avail_percent: num($swap_avail_pct)
      },
      devices: $devices,
      virtualization: {
        balloon:  bool($balloon),
        ksm:      bool($ksm),
        neighbor: num($neighbor)
      },
      benchmarks: {
        read_MBps:  num($mem_read),
        write_MBps: num($mem_write),
        latency_ns: num($mem_lat)
      }
    }
    ' <<<"$_hwjson")"
  disk_devices_json="[]"
  for ((i = 1; i <= ${diskinfo[count]:-0}; i++)); do
    [[ -z ${diskinfo[disk$i.capacity]} ]] && continue
    type="${diskinfo[disk$i.type]}"
    name="${diskinfo[disk$i.name]}"
    usage_json="{}"
    if [[ $type == "HDD" ]]; then
      usage_json="$(jq -n \
        --argjson arr "$usage_json" \
        --arg pcycle "${diskinfo[disk$i.pcycle]:-}" \
        --arg poh "${diskinfo[disk$i.poh]:-}" \
        --arg t "${diskinfo[disk$i.temp]:-}" \
        --arg smart "${diskinfo[disk$i.smart_pass]:-}" \
        --arg s1 "${diskinfo[disk$i.smart_1]:-}" \
        --arg s5 "${diskinfo[disk$i.smart_5]:-}" \
        --arg s187 "${diskinfo[disk$i.smart_187]:-}" \
        --arg s196 "${diskinfo[disk$i.smart_196]:-}" \
        --arg s197 "${diskinfo[disk$i.smart_197]:-}" \
        --arg s198 "${diskinfo[disk$i.smart_198]:-}" \
        '
              def num($v):
                if ($v | type) == "string"
                   and ($v | test("^[+-]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"))
                then ($v | tonumber)
                else null
                end;
              $arr + {
                power_cycles: num($pcycle),
                power_hours:  num($poh),
                temperature:  num($t),
                smart_status: $smart,
                smart: {
                  "01": num($s1),
                  "05": num($s5),
                  "BB": num($s187),
                  "C4": num($s196),
                  "C5": num($s197),
                  "C6": num($s198)
                }
              }
              ')"
    elif [[ $type == "SSD" ]]; then
      usage_json="$(jq -n \
        --argjson arr "$usage_json" \
        --arg pcycle "${diskinfo[disk$i.pcycle]:-}" \
        --arg poh "${diskinfo[disk$i.poh]:-}" \
        --arg t "${diskinfo[disk$i.temp]:-}" \
        --arg smart "${diskinfo[disk$i.smart_pass]:-}" \
        --arg r "${diskinfo[disk$i.read_raw]:-}" \
        --arg w "${diskinfo[disk$i.write_raw]:-}" \
        --arg life "${diskinfo[disk$i.life]:-}" \
        '
              def num($v):
                if ($v | type) == "string"
                   and ($v | test("^[+-]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"))
                then ($v | tonumber)
                else null
                end;
              $arr + {
                power_cycles: num($pcycle),
                power_hours:  num($poh),
                temperature:  num($t),
                smart_status: $smart,
                read:         num($r),
                write:        num($w),
                life_percent: num($life)
              }
              ')"
    elif [[ $type == "NVMe" ]]; then
      usage_json="$(jq -n \
        --argjson arr "$usage_json" \
        --arg pcycle "${diskinfo[disk$i.pcycle]:-}" \
        --arg poh "${diskinfo[disk$i.poh]:-}" \
        --arg t "${diskinfo[disk$i.temp]:-}" \
        --arg smart "${diskinfo[disk$i.smart_pass]:-}" \
        --arg r "${diskinfo[disk$i.read_raw]:-}" \
        --arg w "${diskinfo[disk$i.write_raw]:-}" \
        --arg life "${diskinfo[disk$i.life]:-}" \
        --arg spare "${diskinfo[disk$i.spare]:-}" \
        '
              def num($v):
                if ($v | type) == "string"
                   and ($v | test("^[+-]?(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?$"))
                then ($v | tonumber)
                else null
                end;
              $arr + {
                power_cycles:  num($pcycle),
                power_hours:   num($poh),
                temperature:   num($t),
                smart_status:  $smart,
                read:          num($r),
                write:         num($w),
                life_percent:  num($life),
                spare_percent: num($spare)
              }
              ')"
    fi
    disk_devices_json="$(jq -n \
      --argjson arr "$disk_devices_json" \
      --arg id "$i" \
      --arg name "$name" \
      --arg dev "${diskinfo[disk$i.dev]:-}" \
      --arg type "$type" \
      --arg model "${diskinfo[disk$i.model]:-}" \
      --arg serial "${diskinfo[disk$i.serial]:-}" \
      --arg firmware "${diskinfo[disk$i.firmware]:-}" \
      --arg capacity "${diskinfo[disk$i.capacity]:-}" \
      --arg rpm "${diskinfo[disk$i.rpm]:-}" \
      --arg form "${diskinfo[disk$i.form]:-}" \
      --argjson usage "$usage_json" \
      '
          $arr + [{
            id: ($id|tonumber),
            name: $name,
            device: $dev,
            type: $type,
            model: $model,
            serial: $serial,
            firmware: $firmware,
            capacity: $capacity,
            rotation_rpm: $rpm,
            form_factor: $form,
            health: $usage
          }]
          ')"
  done
  raid_devices_json="[]"
  for ((i = 1; i <= ${diskinfo[raid_count]:-0}; i++)); do
    raid_devices_json="$(jq -n \
      --argjson arr "$raid_devices_json" \
      --arg name "${diskinfo[raid$i.name]:-}" \
      --arg level "${diskinfo[raid$i.level]:-}" \
      --arg devs "${diskinfo[raid$i.devs]:-}" \
      --arg mount "${diskinfo[raid$i.mount]:-}" \
      '
          $arr + [{
            name: $name,
            level: $level,
            members: ($devs | split(" ") | map(select(length>0))),
            mountpoint: $mount
          }]
          ')"
  done
  disk_fio_json="{}"
  for k in "${!diskinfo[@]}"; do
    [[ $k =~ ^fio\.([^\.]+)\.([^\.]+)\.(bw|iops)$ ]] || continue
    rw="${BASH_REMATCH[1]}"
    name="${BASH_REMATCH[2]}"
    metric="${BASH_REMATCH[3]}"
    val="${diskinfo[$k]}"
    disk_fio_json="$(jq -n \
      --argjson obj "$disk_fio_json" \
      --arg rw "$rw" \
      --arg name "$name" \
      --arg metric "$metric" \
      --arg val "$val" \
      '
          $obj
          | .[$rw] = (.[$rw] // {})
          | .[$rw][$name] = (.[$rw][$name] // {})
          | .[$rw][$name][$metric] = ($val|tonumber?)
          ')"
  done
  _hwjson="$hwjson"
  hwjson="$(jq \
    --argjson disks "$disk_devices_json" \
    --argjson raids "$raid_devices_json" \
    --argjson fio "$disk_fio_json" \
    --arg total "${diskinfo[total]:-}" \
    --arg used "${diskinfo[used]:-}" \
    --arg avail "${diskinfo[avail]:-}" \
    --arg p_used "${diskinfo[p_used]:-}" \
    --arg p_avail "${diskinfo[p_avail]:-}" \
    --arg testdir "${diskinfo[testdir]:-}" \
    --arg testdev "${diskinfo[testdev]:-}" \
    --arg testtype "${diskinfo[testdev_type]:-}" \
    --arg members "${diskinfo[testdev_members]:-}" \
    --arg mount "${diskinfo[testdev_mount]:-}" \
    '
    ########################################
    # helpers
    ########################################
    def num($v):
      if ($v // "" | tostring | test("^[0-9]+$"))
      then ($v|tonumber)
      else null
      end;
    ########################################
    # Disk
    ########################################
    .Disk = {
      summary: {
        total_bytes: num($total),
        used_bytes:  num($used),
        avail_bytes: num($avail),
        used_percent: num($p_used),
        avail_percent: num($p_avail)
      },
      devices: $disks,
      raid: $raids,
      test: {
        directory: $testdir,
        device: $testdev,
        device_type: $testtype,
        members: ($members | split(" ") | map(select(length>0))),
        mountpoint: $mount
      },
      benchmarks: {
        fio: $fio
      }
    }
    ' <<<"$_hwjson")"
  _hwjson="$hwjson"
  hwjson="$(jq \
    --arg total "${markinfo[total]:-}" \
    --arg cpu "${markinfo[cpu]:-}" \
    --arg gpu "${markinfo[gpu]:-}" \
    --arg mem "${markinfo[mem]:-}" \
    --arg disk "${markinfo[disk]:-}" \
    '
    def num($v):
      if ($v // "" | tostring | test("^[0-9]+(\\.[0-9]+)?$"))
      then ($v | tonumber)
      else null
      end;
    .Benchmark = {
      total:        num($total),
      cpu:          num($cpu),
      gpu:          num($gpu),
      memory:       num($mem),
      disk:         num($disk)
    }
    ' <<<"$_hwjson")"
}
