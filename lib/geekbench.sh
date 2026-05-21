cleanup_geekbench5() {
  [[ -n $geekbench_tmpdir && -d $geekbench_tmpdir ]] && rm -rf "$geekbench_tmpdir"
}
install_geekbench5() {
  local GB_VER="5.5.1"
  local GB_BASE_URL="https://cdn.geekbench.com"
  local pkg_arch pkg url tmpdir dst_dir

  case "$(uname -m)" in
    x86_64 | amd64 | i386 | i686)
      pkg_arch="Linux"
      ;;
    aarch64 | arm64 | armv7l | armv6l)
      pkg_arch="LinuxARMPreview"
      ;;
    *)
      echo "不支持的 Geekbench 架构：$(uname -m)"
      return 1
      ;;
  esac

  pkg="Geekbench-$GB_VER-$pkg_arch.tar.gz"
  url="$GB_BASE_URL/$pkg"
  tmpdir="$(mktemp -d)" || return 1
  geekbench_tmpdir="$tmpdir"
  trap cleanup_geekbench5 EXIT

  echo "正在准备临时 Geekbench 5 ..."
  if ! curl -L --fail -o "$tmpdir/$pkg" "$url"; then
    echo "下载 Geekbench5 失败。"
    return 1
  fi
  if ! tar -xf "$tmpdir/$pkg" -C "$tmpdir"; then
    echo "解压 Geekbench5 失败。"
    return 1
  fi

  dst_dir="$tmpdir/Geekbench-$GB_VER-$pkg_arch"
  if [[ ! -x $dst_dir/geekbench5 ]]; then
    echo "解压后未找到 geekbench5。"
    return 1
  fi

  export PATH="$dst_dir:$PATH"
}
