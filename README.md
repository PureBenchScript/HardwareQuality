# 硬件质量体检脚本

HardwareQuality 用于查看服务器硬件、系统、CPU、显卡、内存、硬盘和基础性能信息。脚本只会读取信息并运行测试，不会执行包管理器命令，也不会修改用户的软件环境。

## 运行

```bash
bash <(curl -Ls https://raw.githubusercontent.com/PureBenchScript/HardwareQuality/refs/heads/master/hardware.sh)
```

显示帮助：

```bash
bash <(curl -Ls https://raw.githubusercontent.com/PureBenchScript/HardwareQuality/refs/heads/master/hardware.sh) -h
```

常用参数：

```text
-d /path/to/testdir/  设置 fio 硬盘测试路径
-f                   报告不隐藏敏感信息
-j                   JSON 输出
-n                   跳过依赖检查
-o /path/to/file     输出报告到文件，按扩展名区分 ansi/json/纯文本
-p                   隐私模式，跳过公开 Geekbench 测试
-D                   硬盘模式
-F                   快速检测模式，不测试成绩
-S 123456            跳过相应章节
-V                   深度模式，展示全部测试细节
```

## 手动安装依赖

脚本不会代替用户执行包管理器安装命令。缺少依赖时，请按自己的发行版手动安装后再运行。

Debian / Ubuntu / Linux Mint：

```bash
sudo apt update
sudo apt install tar jq curl bc dmidecode lm-sensors pciutils util-linux smartmontools fio sysbench
```

Fedora：

```bash
sudo dnf install tar jq curl bc dmidecode lm_sensors pciutils util-linux smartmontools fio sysbench
```

RHEL / CentOS / AlmaLinux / Rocky Linux / Anolis：

```bash
sudo dnf install epel-release
sudo dnf install tar jq curl bc dmidecode lm_sensors pciutils util-linux smartmontools fio sysbench
```

较旧的 RHEL / CentOS 可将 `dnf` 换成 `yum`。

Arch Linux / Manjaro：

```bash
sudo pacman -S --needed tar jq curl bc dmidecode lm_sensors pciutils util-linux smartmontools fio sysbench
```

Alpine Linux：

```bash
sudo apk add tar jq curl bc dmidecode lm-sensors pciutils util-linux smartmontools fio sysbench
```

openSUSE / SUSE：

```bash
sudo zypper install tar jq curl bc dmidecode sensors pciutils util-linux smartmontools fio sysbench
```

Void Linux：

```bash
sudo xbps-install -S tar jq curl bc dmidecode lm_sensors pciutils util-linux smartmontools fio sysbench
```

macOS：

```bash
brew install tar jq curl bc smartmontools fio sysbench
```

快速检测模式 `-F` 不需要 `sysbench`。macOS 不需要 `dmidecode`、`sensors`、`lspci` 和 `lscpu`。

## Geekbench

Geekbench 不是必需依赖。未找到 `geekbench5` 时，脚本会临时下载 Geekbench 5 到系统临时目录，并在脚本退出时清理。

如果临时准备失败，脚本会跳过 Geekbench CPU/GPU 测试，并继续执行其他项目。若不希望运行公开 Geekbench 测试，可使用 `-p`；若只做快速检测，可使用 `-F`。
