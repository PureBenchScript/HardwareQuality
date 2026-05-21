#!/bin/bash
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NQ_COMMON_RUNTIME="${NQ_COMMON_RUNTIME:-/opt/nodequality/common/runtime.sh}"
source "$NQ_COMMON_RUNTIME"
script_version="v2026-03-05"
declare IP=""
declare IPhide
declare fullinfo=0
declare IPV4
declare IPV6
declare ERRORcode=0
declare shelp
declare -A osinfo
declare -A mbinfo
declare -A cpuinfo
declare -A gpuinfo
declare -A meminfo
declare -A diskinfo
declare -A markinfo
declare -A sinfo
declare -A shead
declare -A sos
declare -A smb
declare -A scpu
declare -A sgpu
declare -A smem
declare -A sdisk
declare -A smark
declare mode_no=0
declare mode_json=0
declare mode_disk=0
declare mode_fast=0
declare mode_skip=""
declare mode_output=0
declare mode_privacy=0
declare mode_verbose=0
declare outputfile=""
declare workdir="$PWD"
declare geekbench_tmpdir=""
declare hwjson
declare ibar=0
declare bar_pid
declare ibar_step=0
declare main_pid=$$
declare PADDING=""
shelp_lines=(
  "硬件质量体检脚本"
  "参数运行：bash <(curl -sL https://raw.githubusercontent.com/PureBenchScript/HardwareQuality/refs/heads/master/hardware.sh) [-d 测试目录] [-f] [-h] [-j] [-n] [-o 输出路径] [-p] [-D] [-F] [-S 章节] [-V]"
  "            -d /path/to/testdir/           设置 fio 硬盘测试路径"
  "            -f                             报告不隐藏敏感信息"
  "            -h                             帮助信息"
  "            -j                             JSON 输出"
  "            -n                             跳过依赖检查"
  "            -o /path/to/file.ansi          输出 ANSI 报告至文件"
  "               /path/to/file.json          输出 JSON 结果至文件"
  "               /path/to/file.anyother      输出纯文本报告至文件"
  "            -p                             隐私模式：跳过公开 Geekbench 测试"
  "            -D                             硬盘模式"
  "            -F                             快速检测模式，不测试成绩"
  "            -S 123456                      跳过相应章节"
  "            -V                             深度模式：展示全部测试细节")
shelp=$(printf "%s\n" "${shelp_lines[@]}")
init_text() {
  swarn[1]="错误：不支持的参数！"
  swarn[9]="错误：不允许跳过所有功能！"
  swarn[10]="错误：输出文件已存在！"
  swarn[11]="错误：输出文件不可写！"
  swarn[12]="错误：测试目录不存在！"
  swarn[13]="错误：测试目录不可读写！"
  sinfo[virt]="正在获取虚拟化信息"
  sinfo[os]="正在获取操作系统信息"
  sinfo[mb]="正在获取主板信息"
  sinfo[cpu]="正在获取 CPU 信息"
  sinfo[cpubench]="Sysbench CPU 测试 "
  sinfo[cpumark]="Geekbench5 CPU "
  sinfo[gpu]="正在获取显卡信息"
  sinfo[gpumark]="Geekbench5 GPU "
  sinfo[mem]="正在获取内存信息"
  sinfo[membench]="Sysbench 内存测试 "
  sinfo[disk]="正在获取硬盘信息"
  sinfo[fio]="Fio 测试 "
  sinfo[lvirt]=18
  sinfo[los]=20
  sinfo[lmb]=16
  sinfo[lcpu]=15
  sinfo[lcpubench]=17
  sinfo[lcpumark]=15
  sinfo[lgpu]=16
  sinfo[lgpumark]=15
  sinfo[lmem]=16
  sinfo[lmembench]=18
  sinfo[ldisk]=16
  sinfo[lfio]=8
  shead[title]="硬件质量体检报告："
  shead[title_lite]="IP 质量体检报告："
  shead[ver]="脚本版本：$script_version"
  shead[bash]="bash <(curl -sL https://raw.githubusercontent.com/PureBenchScript/HardwareQuality/refs/heads/master/hardware.sh)"
  shead[git]="https://github.com/PureBenchScript/HardwareQuality"
  shead[time_raw]=$(TZ="Asia/Shanghai" date +"%Y-%m-%d %H:%M:%S CST")
  shead[time]="报告时间：${shead[time_raw]}"
  shead[ltitle]=18
  shead[ptime]=$(printf '%12s' '')
  sos[virt]="容器/虚拟化：          "
  sos[arch]="架构：                 "
  sos[os]="操作系统/内核：        "
  sos[uptime]="运行时间：             "
  sos[load]="负载：                 "
  sos[status]="进程：                 "
  sos[loc]="区域设置：             "
  sos[docker]="Docker 容器"
  sos[podman]="Podman 容器"
  sos[lxc]="LXC 容器"
  sos["lxc-libvirt"]="LXC(libvirt) 容器"
  sos["systemd-nspawn"]="systemd-nspawn 容器"
  sos[openvz]="OpenVZ 容器"
  sos[rkt]="rkt 容器"
  sos[proot]="proot 容器"
  sos[pouch]="Pouch 容器"
  sos[kvm]="KVM 虚拟机"
  sos[qemu]="QEMU 虚拟机"
  sos[amazon]="Amazon EC2（Nitro/KVM）"
  sos[vmware]="VMware 虚拟机"
  sos[microsoft]="Hyper-V 虚拟机"
  sos[xen]="Xen 虚拟机"
  sos[oracle]="VirtualBox 虚拟机"
  sos[parallels]="Parallels 虚拟机"
  sos[bhve]="bhyve 虚拟机"
  sos[uml]="User-Mode Linux"
  sos[bochs]="Bochs 模拟器"
  sos[zvm]="IBM z/VM"
  sos[powervm]="IBM PowerVM"
  sos[qnx]="QNX Hypervisor"
  sos[acrn]="ACRN Hypervisor"
  sos[apple]="Apple Virtualization"
  sos[sre]="LMHS SRE Hypervisor"
  sos[google]="Google Compute Engine"
  sos[wsl]="WSL（Windows Subsystem for Linux）"
  sos["virtual-machine"]="虚拟机"
  sos["physical-machine"]="物理机"
  sos[unknown]="未知环境"
  sos[title]="一、操作系统信息"
  sos[d]="天"
  sos[h]="小时"
  sos[m]="分钟"
  sos[q]="，"
  sos[user]="用户"
  sos[proc]="进程"
  sos[svc]="活跃/总服务"
  smb[title]="二、主板信息"
  smb[mb]="主板：    "
  smb[bios]="BIOS：    "
  smb[chip]="芯片组：  "
  smb[audio]="声卡：    "
  smb[net]="网卡：    "
  smb[ver]="版本"
  smb[s]="个"
  scpu[title]="三、CPU 测评"
  scpu[cpu]="CPU：     "
  scpu[cache]="缓存：    "
  scpu[flag]="指令集：  "
  scpu[temp]="温度：    "
  scpu[sysbench]="Sysbench："
  scpu[geekbench]="GB5 成绩： "
  scpu[url]="详细结果："
  scpu[singlet]="单线程"
  scpu[multit]="多线程"
  scpu[base]="GB5 基准： "
  scpu[single]="GB5 单核： "
  scpu[multi]="GB5 多核： "
  scpu[num]="颗"
  scpu[step]="步进"
  scpu[gen]="代"
  scpu[core]="核心"
  scpu[thread]="线程"
  scpu[limit1]="限制"
  scpu[limit2]="进程"
  scpu[usage]="利用率"
  scpu[min]="待机 "
  scpu[max]="负载 "
  scpu[lnum]=1
  scpu[lstep]=2
  scpu[lgen]=1
  scpu[lcore]=2
  scpu[lthread]=2
  scpu[llimit]=4
  scpu[lusage]=3
  sgpu[title]="四、显卡测评"
  sgpu[gpu]="显卡：    "
  sgpu[ft]="特性：    "
  sgpu[temp]="温度：    "
  sgpu[base]="GB5 基准： "
  sgpu[score]="GB5 成绩： "
  sgpu[url]="详细结果："
  sgpu[1]="独显"
  sgpu[0]="集显"
  sgpu[driver]="驱动程序"
  sgpu[min]="待机 "
  sgpu[max]="负载 "
  smem[title]="五、内存测评"
  smem[mem]="内存：    "
  smem[swap]="交换：    "
  smem[reuse]="超开指标："
  smem[nb]="邻居数量："
  smem[sysbench]="Sysbench："
  smem[total]="总容量"
  smem[used]="已用"
  smem[avail]="可用"
  smem[balloon]="气球回收"
  smem[ksm]="KSM 复用"
  smem[nbnum]="个容器"
  smem[read]="读取"
  smem[write]="写入"
  smem[lat]="延迟"
  smem[ltotal]=7
  sdisk[title]="六、硬盘测评"
  sdisk[disk]="硬盘：    "
  sdisk[dir]="测试设备："
  sdisk[fio]="Fio 测试： "
  sdisk[crystal]="Crystal： "
  sdisk[atto]="ATTO：    "
  sdisk[read]="读取：    "
  sdisk[write]="写入：    "
  sdisk[count]="数量 "
  sdisk[total]="总容量 "
  sdisk[used]="已用容量 "
  sdisk[avail]="可用容量 "
  sdisk[po]="通电"
  sdisk[times]="次"
  sdisk[lf]="寿"
  sdisk[sp]="备"
  sdisk[lcount]=2
  sdisk[ltotal]=3
  sdisk[lused]=4
  sdisk[lavail]=4
  sdisk[lpo]=3
  sdisk[llf]=1
  sdisk[lsp]=1
  smark[title]="七、HQ 硬件加权评分"
  smark[item]="项目：    "
  smark[mark]="分数：    "
  smark[total]="总 分"
  smark[mem]="内 存"
  smark[disk]="硬 盘"
  smark[ltotal]=5
  smark[lmem]=5
  smark[ldisk]=5
}
check_dependencies() {
  local is_darwin=0
  local -a required_deps=()
  [[ "$(uname)" == "Darwin" ]] && is_darwin=1

  required_deps=(tar jq curl bc smartctl fio)
  if [[ $is_darwin -eq 0 ]]; then
    required_deps+=(dmidecode sensors lspci lscpu)
  fi
  if [[ $mode_fast -eq 0 ]]; then
    required_deps+=(sysbench)
  fi

  nq_check_dependencies "脚本不会执行包管理器命令，请参考 README 的包管理器安装指南后重试。" "${required_deps[@]}"

  if [[ $mode_fast -eq 0 && $mode_privacy -eq 0 ]] && ! command -v geekbench5 >/dev/null 2>&1; then
    install_geekbench5 || {
      echo -e "${Font_Yellow}提示：未能准备 geekbench5，将跳过 Geekbench CPU/GPU 测试。${Font_Suffix}"
      echo "如需 Geekbench 测试，请手动安装 geekbench5 并确保它在 PATH 中；或使用 -p / -F 跳过相关测试。"
    }
  fi
}

source "$script_dir/lib/geekbench.sh"
source "$script_dir/lib/system.sh"
source "$script_dir/lib/cpu.sh"
source "$script_dir/lib/gpu.sh"
source "$script_dir/lib/memory.sh"
source "$script_dir/lib/disk.sh"
source "$script_dir/lib/render.sh"
source "$script_dir/lib/output.sh"

get_opts() {
  local args=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -[dloS])
        args+=("$1")
        if [[ $# -gt 1 && $2 != -* ]]; then
          args+=("$2")
          shift
        fi
        shift
        ;;
      -[doS]*)
        ERRORcode=1
        shift
        ;;
      -[fhjnpDFV]*)
        local opt="$1"
        shift
        for ((i = 1; i < ${#opt}; i++)); do
          args+=("-${opt:i:1}")
        done
        ;;
      --* | -*[!-]*)
        args+=("$1")
        shift
        ;;
      -*)
        ERRORcode=1
        shift
        ;;
      *) shift ;;
    esac
  done
  set -- "${args[@]}"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -d)
        shift
        [[ $1 == -* ]] && ERRORcode=1 && break
        workdir="${1%/}"
        [[ ! -d $workdir ]] && {
          ERRORcode=12
          break
        }
        [[ ! -r $workdir || ! -w $workdir ]] && {
          ERRORcode=13
          break
        }
        shift
        ;;
      -f)
        fullinfo=1
        shift
        ;;
      -h)
        show_help
        shift
        ;;
      -j)
        mode_json=1
        shift
        ;;
      -n)
        mode_no=1
        shift
        ;;
      -o)
        shift
        [[ $1 == -* ]] && {
          ERRORcode=1
          break
        }
        mode_output=1
        outputfile="$1"
        [[ -z $outputfile ]] && {
          ERRORcode=1
          break
        }
        [[ -e $outputfile ]] && {
          ERRORcode=10
          break
        }
        touch "$outputfile" 2>/dev/null || {
          ERRORcode=11
          break
        }
        shift
        ;;
      -p)
        mode_privacy=1
        shift
        ;;
      -D)
        mode_disk=1
        shift
        ;;
      -F)
        mode_fast=1
        shift
        ;;
      -S)
        shift
        if [[ $# -gt 0 ]]; then
          mode_skip="$1"
          shift
        else
          ERRORcode=1
        fi
        ;;
      -V)
        mode_verbose=1
        shift
        ;;
      -*)
        ERRORcode=1
        shift
        ;;
      *) shift ;;
    esac
  done
  [[ $mode_disk -eq 1 ]] && mode_skip+="2345"
  [[ $mode_disk -eq 1 && $mode_skip == *"6"* ]] && ERRORcode=9
  [[ $mode_disk -eq 1 && $mode_fast -eq 1 ]] && ERRORcode=9
  [[ $mode_skip == *"1"* && $mode_skip == *"2"* && $mode_skip == *"3"* && $mode_skip == *"4"* && $mode_skip == *"5"* && $mode_skip == *"6"* ]] && ERRORcode=9
}
show_help() {
  echo -ne "\r$shelp\n"
  exit 0
}
check_Hardware() {
  IP=$1
  ibar_step=0
  hwjson='{
        "Head": {},
        "OS": {},
        "Motherboard": {},
        "CPU": {},
        "GPU": {},
        "Memory": {},
        "Disk": {},
        "Benchmark": {}
    }'
  [[ $2 -eq 4 ]] && hide_ipv4 $IP
  [[ $2 -eq 6 ]] && hide_ipv6 $IP
  get_virt
  [[ $mode_skip != *"1"* ]] && get_os
  [[ $mode_skip != *"2"* ]] && get_mb
  [[ $mode_skip != *"3"* ]] && get_cpu
  [[ $mode_skip != *"3"* && $mode_fast -eq 0 ]] && test_cpu_sysbench
  [[ $mode_skip != *"3"* && $mode_fast -eq 0 && $mode_privacy -eq 0 ]] && test_cpu_gb5
  [[ $mode_skip != *"4"* ]] && get_gpu
  [[ $mode_skip != *"4"* && $mode_fast -eq 0 && $mode_privacy -eq 0 ]] && test_gpu
  [[ $mode_skip != *"5"* ]] && get_mem
  [[ $mode_skip != *"5"* && $mode_fast -eq 0 ]] && test_mem
  [[ $mode_skip != *"6"* ]] && get_disk
  [[ $mode_skip != *"6"* && $mode_fast -eq 0 ]] && test_disk
  [[ $mode_skip != *"7"* && $mode_fast != 1 && ($mode_skip != *3* || $mode_skip != *4* || $mode_skip != *5* || $mode_skip != *6*) ]] && get_mark
  echo -ne "$Font_LineClear" 1>&2
  local hw_report=$(
    show_head
    [[ $mode_skip != *"1"* ]] && show_os
    [[ $mode_skip != *"2"* ]] && show_mb
    [[ $mode_skip != *"3"* ]] && show_cpu
    [[ $mode_skip != *"4"* ]] && show_gpu
    [[ $mode_skip != *"5"* ]] && show_mem
    [[ $mode_skip != *"6"* ]] && show_disk
    [[ $mode_skip != *"7"* && $mode_fast != 1 && ($mode_skip != *3* || $mode_skip != *4* || $mode_skip != *5* || $mode_skip != *6*) ]] && show_mark
    show_tail
  )
  [[ mode_json -eq 1 || mode_output -eq 1 ]] && save_json
  [[ mode_json -eq 0 ]] && echo -ne "\r$hw_report\n"
  [[ mode_json -eq 1 ]] && echo -ne "\r$hwjson\n"
  echo -ne "\r\n"
  if [[ mode_output -eq 1 ]]; then
    case "$outputfile" in
      *.[aA][nN][sS][iI])
        echo "$hw_report" >>"$outputfile" 2>/dev/null
        ;;
      *.[jJ][sS][oO][nN])
        echo "$hwjson" >>"$outputfile" 2>/dev/null
        ;;
      *) echo -e "$hw_report" | sed 's/\x1b\[[0-9;]*[mGKHF]//g' >>"$outputfile" 2>/dev/null ;;
    esac
  fi
}
adaptoslocale
get_ipv4
get_ipv6
[[ -n $NQENV ]] && eval "$NQENV"
get_opts "$@"
init_text
if [[ $ERRORcode -ne 0 ]]; then
  echo -ne "\r$Font_B$Font_Red${swarn[$ERRORcode]}$Font_Suffix\n"
  exit $ERRORcode
fi
[[ $mode_no -eq 0 ]] && check_dependencies 1>&2
if [[ -n $IPV4 ]]; then
  check_Hardware "$IPV4" 4
else
  check_Hardware "$IPV6" 6
fi
