#!/usr/bin/env bash
# background-select —— 本地随机 / 在线随机 / wallhaven 定向选图 / 关键词检索
set -uo pipefail

LOCAL_DIR="${BW_LOCAL_DIR:-${HOME}/Pictures/Wallpapers}"
SAVE_DIR="${LOCAL_DIR}/wallhaven"
ONLINE_DIR="${LOCAL_DIR}/api-random-download"
GALLERY_DIR="${LOCAL_DIR}/gallery"
KEEP="${BW_KEEP:-60}"
ONLINE_KEEP="${BW_ONLINE_KEEP:-40}"
ONLINE_TRIES="${BW_ONLINE_TRIES:-4}"
GALLERY_KEEP="${BW_GALLERY_KEEP:-40}"
CAND_DIR=""
CAND_UA=()
MIN_RES="${BW_MIN_RES:-2560x1440}"
RATIO="${BW_RATIO:-16x9}"
PURITY="${BW_PURITY:-100}"
UPSCALE_THRESHOLD="${BW_UPSCALE:-1920}"
UPSCALE_MODE="${BW_UPSCALE_MODE:-quality}"
API_HOST="wallhaven.cc"
CDN_HOST="w.wallhaven.cc"
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

DEFAULT_ONLINE_SOURCES=(
  "https://rimg.zhuqiy.top/api/random?type=pc"
  "https://acg.yaohud.cn/dm/adaptive.php"
  "https://www.dmoe.cc/random.php"
  "https://random.moejue.cn/randbg?type=pc&size=0"
)
ONLINE_SOURCES=()

UBUNTU_MIRROR="${BW_UBUNTU_MIRROR:-https://mirrors.tuna.tsinghua.edu.cn/ubuntu/pool/main/u/ubuntu-wallpapers}"
DEFAULT_UBUNTU_DEBS=(
  ubuntu-wallpapers_26.10.1_all.deb
  ubuntu-wallpapers-resolute_26.10.1_all.deb
  ubuntu-wallpapers-questing_25.10.2_all.deb
  ubuntu-wallpapers-plucky_25.04.2_all.deb
  ubuntu-wallpapers-oracular_25.04.2_all.deb
  ubuntu-wallpapers-noble_24.04.2_all.deb
)
UBUNTU_DEBS=()

EP_GITHUB="https://api.github.com/repos"
EP_GNOME_API="https://gitlab.gnome.org/api/v4/projects/GNOME%2Fgnome-backgrounds/repository/tree?path=backgrounds&per_page=100"
EP_GNOME_BASE="https://gitlab.gnome.org/GNOME/gnome-backgrounds/-/raw/main/backgrounds/"
EP_KDE_API="https://invent.kde.org/api/v4/projects/plasma%2Fplasma-workspace-wallpapers/repository/tree"
EP_KDE_BASE="https://invent.kde.org/plasma/plasma-workspace-wallpapers/-/raw/master"
EP_KDESTORE_API="https://api.kde-look.org/ocs/v1/content/data?categories=299&pagesize=20&sort=downloads"

CONF_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/background-select"
CFG="${BW_CONFIG:-}"
if [[ -z "$CFG" ]]; then
  for c in "$CONF_DIR/config.yaml" "$CONF_DIR/config.yml" "$CONF_DIR/config.json"; do
    [[ -f "$c" ]] && { CFG="$c"; break; }
  done
fi
CFG="${CFG:-$CONF_DIR/config.yaml}"

# yaml 用 python 转成 json 缓存在内存里，后面都走 jq
CFG_JSON=""
cfg_to_json() {
  local out
  case "$CFG" in
  *.yaml | *.yml)
    if command -v yq >/dev/null 2>&1; then
      if ! out=$(yq -o=json '.' "$CFG" 2>&1); then
        printf '配置解析失败: %s\n%s\n' "$CFG" "$out" >&2
        notify-send -a "壁纸" -u critical "配置读不了" "config.yaml 缩进或语法有误" 2>/dev/null
        return 1
      fi
      if ! printf '%s' "$out" | jq -e . >/dev/null 2>&1; then
        printf '配置解析失败: %s\n%s\n' "$CFG" "$out" >&2
        notify-send -a "壁纸" -u critical "配置读不了" "config.yaml 缩进或语法有误" 2>/dev/null
        return 1
      fi
    else
      out=$(python3 -c 'import sys, yaml, json
try:
    d = yaml.safe_load(sys.stdin) or {}
except Exception as e:
    sys.stderr.write(str(e) + "\n")
    sys.exit(1)
json.dump(d, sys.stdout)' <"$CFG" 2>&1) || out=""
    fi
    if [[ -z "$out" ]]; then
      printf '配置解析失败: %s\n%s\n' "$CFG" "$out" >&2
      notify-send -a "壁纸" -u critical "配置读不了" "config.yaml 缩进或语法有误" 2>/dev/null
      return 1
    fi
    printf '%s' "$out"
    ;;
  *) cat "$CFG" ;;
  esac
}

cfg_jq() { jq -r "$1" <<<"$CFG_JSON"; }

declare -A OPT_KIND OPT_LABEL OPT_TAGS OPT_CAT OPT_SORT OPT_ATLEAST OPT_MENU OPT_PARENT
declare -A OPT_TYPE OPT_REPO OPT_PATH OPT_URL
OPT_ORDER=()
GLOBAL_TAGS=""
GLOBAL_CAT="111"
GLOBAL_SORT="sorting=random"

load_config() {
  local rows k kind label tags cat sort atleast menu parent
  [[ -f "$CFG" ]] || return 1
  CFG_JSON=$(cfg_to_json) || return 1
  [[ -n "$CFG_JSON" ]] || return 1
  jq -e '.options' <<<"$CFG_JSON" >/dev/null 2>&1 || return 1

  read_rows() {
    jq -r "$1" <<<"$CFG_JSON" | while IFS= read -r line; do
      printf '%s\n' "$line"
    done
  }

  add_option() {
    [[ -n "$1" ]] || return 0
    OPT_ORDER+=("$1")
    OPT_KIND[$1]="$2"
    OPT_LABEL[$1]="$3"
    OPT_TAGS[$1]="$4"
    OPT_CAT[$1]="$5"
    OPT_SORT[$1]="$6"
    OPT_ATLEAST[$1]="$7"
    OPT_MENU[$1]="$8"
    OPT_PARENT[$1]="${9:-}"
  }

  rows=$(jq -r '.options | to_entries[] | [
      .key,
      (.value.kind // "wallhaven"),
      (.value.label // .key),
      ((.value.tags // []) | join(" ")),
      (.value.categories // ""),
      (.value.sort // ""),
      (.value.atleast // ""),
      ((.value.menu // false) | tostring)
    ] | join("\u001f")' <<<"$CFG_JSON") || return 1
  while IFS=$'\x1f' read -r k kind label tags cat sort atleast menu; do
    add_option "$k" "$kind" "$label" "$tags" "$cat" "$sort" "$atleast" "$menu" ""
  done <<<"$rows"

  # kind: source 下面的 sources 段，注册成 gallery 选项
  rows=$(jq -r '.options | to_entries[] | select((.value.kind // "") == "source") | .key as $p |
      (.value.sources // {}) | to_entries[] |
      [.key, (.value.label // .key), ((.value.menu // false) | tostring),
       (.value.type // "github"), (.value.repo // ""), (.value.path // ""),
       (.value.url // ""), $p] | join("\u001f")' <<<"$CFG_JSON") || return 1
  while IFS=$'\x1f' read -r k label menu type repo path url parent; do
    [[ -n "$k" ]] || continue
    add_option "$k" "gallery" "$label" "" "" "" "" "$menu" "$parent"
    OPT_TYPE[$k]="$type"
    OPT_REPO[$k]="$repo"
    OPT_PATH[$k]="$path"
    OPT_URL[$k]="$url"
  done <<<"$rows"

  # 全局接口地址
  local ev
  ev=$(jq -r '.global.endpoints // {} | to_entries[] | "\(.key)\u001f\(.value)"' <<<"$CFG_JSON")
  while IFS=$'\x1f' read -r k evv; do
    case "$k" in
    github) EP_GITHUB="$evv" ;;
    gnome_api) EP_GNOME_API="$evv" ;;
    gnome_base) EP_GNOME_BASE="$evv" ;;
    kde_api) EP_KDE_API="$evv" ;;
    kde_base) EP_KDE_BASE="$evv" ;;
    kdestore_api) EP_KDESTORE_API="$evv" ;;
    ubuntu_mirror) UBUNTU_MIRROR="$evv" ;;
    esac
  done <<<"$ev"

  mapfile -t ONLINE_SOURCES < <(jq -r '(.global.online_sources // []) | .[]' <<<"$CFG_JSON")
  mapfile -t UBUNTU_DEBS < <(jq -r '(.global.ubuntu_debs // []) | .[]' <<<"$CFG_JSON")
  GLOBAL_TAGS=$(cfg_jq '(.global.tags // []) | join(" ")' 2>/dev/null)
  GLOBAL_CAT=$(cfg_jq '.global.categories // "111"' 2>/dev/null)
  GLOBAL_SORT=$(cfg_jq '.global.sort // "sorting=random"' 2>/dev/null)
  local v
  v=$(cfg_jq '.global.min_resolution // empty' 2>/dev/null)
  [[ -n "$v" ]] && MIN_RES="$v"
  v=$(cfg_jq '.global.ratio // empty' 2>/dev/null)
  [[ -n "$v" ]] && RATIO="$v"
  v=$(cfg_jq '.global.purity // empty' 2>/dev/null)
  [[ -n "$v" ]] && PURITY="$v"
  return 0
}

if ! load_config; then
  OPT_ORDER=(local online source search)
  OPT_KIND[local]=local OPT_KIND[online]=online
  OPT_KIND[source]=source OPT_KIND[search]=search
  OPT_LABEL[local]="本地壁纸" OPT_LABEL[online]="在线随机动漫"
  OPT_LABEL[source]="指定来源" OPT_LABEL[search]="关键词搜索"
  OPT_MENU[local]=true OPT_MENU[online]=true
  OPT_MENU[source]=true OPT_MENU[search]=true
fi

((${#ONLINE_SOURCES[@]})) || ONLINE_SOURCES=("${DEFAULT_ONLINE_SOURCES[@]}")
((${#UBUNTU_DEBS[@]})) || UBUNTU_DEBS=("${DEFAULT_UBUNTU_DEBS[@]}")

# 环境变量优先级高于配置文件
MIN_RES="${BW_MIN_RES:-$MIN_RES}"
RATIO="${BW_RATIO:-$RATIO}"
PURITY="${BW_PURITY:-$PURITY}"

# 全局 tag 打底，选项自带 tag 覆盖它
eff_tags() {
  local key="$1" extra="${2:-}"
  local -a all=() out=()
  local t
  local -A seen=()

  # 关键词在前，其次是选项自带 tag，最后是全局 tag
  [[ -n "$extra" ]] && all+=($extra)
  if [[ -n "$key" && -n "${OPT_TAGS[$key]:-}" ]]; then
    all+=(${OPT_TAGS[$key]})
  fi
  all+=($GLOBAL_TAGS)

  for t in "${all[@]}"; do
    [[ -n "$t" ]] || continue
    [[ -n "${seen[$t]:-}" ]] && continue
    seen[$t]=1
    out+=("$t")
  done
  printf '%s' "${out[*]}"
}

wh_query() {
  local key="$1" extra="${2:-}"
  local tags cat q
  tags=$(eff_tags "$key" "$extra")
  cat="$GLOBAL_CAT"
  [[ -n "$key" && -n "${OPT_CAT[$key]:-}" ]] && cat="${OPT_CAT[$key]}"
  q="categories=$cat"
  [[ -n "$tags" ]] && q+="&q=$(encode "$tags")"
  printf '%s' "$q"
}

notify_wall() {
  local summary="$1" body="${2:-}" icon="${3:-}"
  local -a a=(-a "壁纸" -h "string:x-canonical-private-synchronous:wallpaper" -t 2500)
  [[ -n "$icon" ]] && a+=(-i "$icon")
  notify-send "${a[@]}" "$summary" ${body:+"$body"} 2>/dev/null
}

die() {
  notify-send -a "壁纸" -u critical -h "string:x-canonical-private-synchronous:wallpaper" "壁纸出错了" "$1" 2>/dev/null
  echo "$1" >&2
  exit 1
}

usage() {
  cat <<EOF
用法: $(basename "$0") [动作 | 预设名 | 关键词] [-h]

  $(basename "$0")                  fuzzel 菜单
  $(basename "$0") local            打开 waypaper 选本地壁纸
  $(basename "$0") online           在线随机动漫（四源轮询，先上墙再后台放大）
  $(basename "$0") source           选壁纸来源（GNOME / KDE / Fedora 等）
  $(basename "$0") gnome            直接抽一张该来源的（kde/fedora/elementary/popos/opensuse/alcy）
  $(basename "$0") anime            按预设取一张（见 --list）
  $(basename "$0") 星空              其他词直接当关键词搜
  $(basename "$0") -s "cloud sky"   显式搜索
  $(basename "$0") -p 110 thing     指定 purity（100/010/001 任意组合，默认 100）
  $(basename "$0") --list           列出全部预设

环境变量: BW_KEEP BW_ONLINE_KEEP BW_MIN_RES BW_RATIO BW_LOCAL_DIR
          BW_UPSCALE=宽度阈值(默认1920)  BW_UPSCALE_MODE=quality|fast|off
          BW_PURITY=100|010|001 等纯度组合（默认100）
          BW_GALLERY_KEEP=官方图库保留张数（默认40）
EOF
}

doh_ip() {
  curl -s -m 8 -H 'accept: application/dns-json' \
    "https://cloudflare-dns.com/dns-query?name=$1&type=A" |
    jq -r '[.Answer[]? | select(.type == 1) | .data][0] // empty'
}

resolve_hosts() {
  local a c
  a=$(doh_ip "$API_HOST") || true
  [[ -n "$a" ]] || die "DNS 解析失败"
  c=$(doh_ip "$CDN_HOST") || true
  [[ -n "$c" ]] || c="$a"
  RES_API=(--resolve "$API_HOST:443:$a")
  RES_CDN=(--resolve "$CDN_HOST:443:$c")
}

encode() { jq -rn --arg v "$1" '$v|@uri'; }

prune() {
  local dir="$1" keep="$2"
  [[ -d "$dir" ]] || return 0
  cd "$dir" 2>/dev/null || return 0
  ls -t | tail -n +$((keep + 1)) | while read -r f; do rm -f -- "$f"; done
}

apply_image() {
  local img="$1" pdir="${2:-}" pkeep="${3:-0}" note="${4:-}" dim
  awww img "$img" --transition-duration 2 --transition-type center --transition-fps 60 ||
    die "应用壁纸失败"
  (
    [[ -x "$HOME/.config/scripts/matugen-update.sh" ]] &&
      "$HOME/.config/scripts/matugen-update.sh" "$img" >/dev/null 2>&1
    sleep 0.8
    [[ -x "$HOME/.config/scripts/niri_set_overview_blur_dark_bg.sh" ]] &&
      "$HOME/.config/scripts/niri_set_overview_blur_dark_bg.sh" >/dev/null 2>&1
    pkill -SIGUSR1 kitty 2>/dev/null
    [[ -n "$pdir" ]] && prune "$pdir" "$pkeep"
  ) &
  dim=$(identify -ping -format '%wx%h' "$img" 2>/dev/null)
  notify_wall "壁纸已换" "$(basename "$img")${dim:+ · $dim}${note:+ · $note}" "$img"
}

# 从一批候选里挑分辨率最高的（并列时取文件更大的），没挑到返回 1
pick_best_files() {
  local f w s best="" bestw=0 bests=0
  for f in "$@"; do
    [[ -s "$f" ]] || continue
    (($(stat -c%s "$f") > 20480)) || continue
    [[ "$(file -b --mime-type "$f")" == image/* ]] || continue
    w=$(identify -ping -format '%w' "$f" 2>/dev/null || echo 0)
    s=$(stat -c%s "$f")
    if ((w > bestw)) || ((w == bestw && s > bests)); then
      best="$f" bestw="$w" bests="$s"
    fi
  done
  [[ -n "$best" ]] || return 1
  printf '%s\n' "$best"
}

# 并行抓一批候选，参数是 URL，结果落在 $CAND_DIR/.cand-N
fetch_candidates() {
  local -a pids=()
  local i=0 u
  for u in "$@"; do
    i=$((i + 1))
    curl -sL "${CAND_UA[@]}" --connect-timeout 10 -m 120 -o "${CAND_DIR}/.cand-$i" "$u" &
    pids+=("$!")
  done
  ((${#pids[@]})) && wait "${pids[@]}" 2>/dev/null
  return 0
}

# 统一收尾：上墙 → 后台放大 → 清理别的候选
finish_image() {
  local img="$1" keepdir="$2" keep="${3:-0}" note="${4:-}" w f
  for f in "${CAND_DIR}"/.cand-*; do
    [[ -e "$f" && "$f" != "$img" ]] && rm -f "$f"
  done
  apply_image "$img" "$keepdir" "$keep" "$note"
  w=$(identify -ping -format '%w' "$img" 2>/dev/null || echo 0)
  setsid -f "$0" --upscale "$img" "$w" >/dev/null 2>&1
}

ext_of_mime() {
  case "$(file -b --mime-type "$1")" in
    image/jpeg) echo jpg ;;
    image/png) echo png ;;
    image/webp) echo webp ;;
    image/jxl) echo jxl ;;
    image/svg+xml) echo svg ;;
    *) echo img ;;
  esac
}

upscale_bg() {
  local src="$1" w="${2:-0}" dst
  ((w > 0 && w < UPSCALE_THRESHOLD)) || return 0
  dst="${src%.*}.up2x.png"
  case "$UPSCALE_MODE" in
  off) return 0 ;;
  fast)
    command -v magick >/dev/null 2>&1 || return 0
    notify_wall "顺便放大一下" "${w}px 宽，快速模式处理中"
    magick "$src" -filter Lanczos -resize 200% -unsharp 0x0.6 "$dst" 2>/dev/null || {
      rm -f "$dst"
      return 0
    }
    ;;
  *)
    command -v waifu2x-ncnn-vulkan >/dev/null 2>&1 || return 0
    notify_wall "顺便放大一下" "${w}px 宽，waifu2x 处理中"
    nice -n 10 waifu2x-ncnn-vulkan -i "$src" -o "$dst" -n 1 -s 2 -t 0 \
      >/dev/null 2>&1 || {
      rm -f "$dst"
      return 0
    }
    ;;
  esac
  [[ -s "$dst" ]] || return 0
  awww img "$dst" --transition-duration 1 --transition-type fade --transition-fps 60 ||
    return 0
}

current_wallpaper() {
  awww query 2>/dev/null | sed -n 's/.*currently displaying: image: //p' | head -1
}

# 打开 waypaper，选中壁纸后自动关掉窗口
local_pick() {
  waypaper_pick
}

waypaper_pick() {
  local folder="${1:-}" before after pid im
  im=$(im_state)
  before=$(current_wallpaper)
  if [[ -n "$folder" ]]; then
    waypaper --folder "$folder" >/dev/null 2>&1 &
  else
    waypaper >/dev/null 2>&1 &
  fi
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 0.4
    after=$(current_wallpaper)
    if [[ -n "$after" && "$after" != "$before" ]]; then
      sleep 0.3
      kill "$pid" 2>/dev/null
      break
    fi
  done
  wait "$pid" 2>/dev/null
  im_restore "$im"
}

online_pick() {
  mkdir -p "$ONLINE_DIR"
  local best out ext i
  local -a urls=()
  for ((i = 1; i <= ONLINE_TRIES; i++)); do
    urls+=("${ONLINE_SOURCES[$(((i - 1) % ${#ONLINE_SOURCES[@]}))]}")
  done

  CAND_DIR="$ONLINE_DIR"
  CAND_UA=(-A "$UA")
  fetch_candidates "${urls[@]}"
  best=$(pick_best_files "$ONLINE_DIR"/.cand-*) || die "在线源全部失败"
  ext=$(ext_of_mime "$best")
  out="$ONLINE_DIR/wall_$(date +%s).${ext}"
  mv -f "$best" "$out"
  finish_image "$out" "$ONLINE_DIR" "$ONLINE_KEEP" "在线随机"
}

fetch_apply() {
  local qs="$1" key="${2:-}" json total url id ext out
  local res="$MIN_RES" sort="$GLOBAL_SORT"
  if [[ -n "$key" ]]; then
    [[ -n "${OPT_ATLEAST[$key]:-}" ]] && res="${OPT_ATLEAST[$key]}"
    [[ -n "${OPT_SORT[$key]:-}" ]] && sort="${OPT_SORT[$key]}"
  fi
  [[ "$sort" == *random* ]] && sort="sorting=random&seed=$RANDOM$RANDOM"
  local base="https://${API_HOST}/api/v1/search?$1&purity=${PURITY}&atleast=${res}&ratios=${RATIO}"

  json=$(curl -s -m 25 "${RES_API[@]}" "$base&$sort")
  # 按收藏数排序时页码固定，随机翻一页换换花样
  if [[ "$sort" == *favorites* ]]; then
    local last page
    last=$(jq -r '.meta.last_page // 1' <<<"$json" 2>/dev/null)
    [[ "$last" =~ ^[0-9]+$ ]] && (( last > 1 )) && {
      page=$(( RANDOM % last + 1 ))
      json=$(curl -s -m 25 "${RES_API[@]}" "$base&$sort&page=$page")
    }
  fi
  [[ -n "$json" ]] || die "接口无响应"
  total=$(jq -r '.meta.total // 0' <<<"$json" 2>/dev/null)
  [[ "$total" =~ ^[0-9]+$ ]] || die "接口返回异常"
  ((total > 0)) || die "没搜到符合条件的图"
  # 同一页里挑分辨率最高的那张
  url=$(jq -r '[.data[]? | select(.resolution)] | sort_by(.resolution | split("x")[0] | tonumber) | last | .path // empty' <<<"$json")
  id=$(jq -r '[.data[]? | select(.resolution)] | sort_by(.resolution | split("x")[0] | tonumber) | last | .id // empty' <<<"$json")
  [[ -n "$url" && -n "$id" ]] || die "解析图片地址失败"

  ext="${url##*.}"
  mkdir -p "$SAVE_DIR"
  out="$SAVE_DIR/wallhaven-$id.$ext"

  if [[ ! -f "$out" ]]; then
    curl -sL -m 120 "${RES_CDN[@]}" -o "$out" "$url" || {
      rm -f "$out"
      die "下载失败"
    }
    [[ "$(file -b --mime-type "$out")" == image/* ]] || {
      rm -f "$out"
      die "下回来的不是图片"
    }
  fi

  finish_image "$out" "$SAVE_DIR" "$KEEP" "候选中 ${total} 张"
}

save_current() {
  local cur dst base ext
  cur=$(awww query 2>/dev/null | sed -n 's/.*currently displaying: image: //p' | head -1)
  [[ -n "$cur" && -f "$cur" ]] || die "拿不到当前壁纸"
  base=$(basename "$cur")
  ext="${base##*.}"
  [[ "$(dirname "$cur")" == "$LOCAL_DIR" ]] && {
    notify_wall "不用存" "这张已经在本地了"
    return 0
  }
  dst="$LOCAL_DIR/local-$(date +%Y%m%d-%H%M%S).${ext}"
  cp -- "$cur" "$dst" || die "复制失败"
  notify_wall "已存到本地" "$(basename "$dst")"
}

im_state() { fcitx5-remote -n 2>/dev/null; }

im_english() { fcitx5-remote -s keyboard-us >/dev/null 2>&1; }

im_restore() {
  local name="${1:-}"
  [[ -n "$name" && "$name" != keyboard-us ]] && fcitx5-remote -s "$name" >/dev/null 2>&1
  return 0
}

pick_one() {
  local -a a=()
  mapfile -t a
  ((${#a[@]})) || return 1
  printf '%s\n' "${a[RANDOM % ${#a[@]}]}"
}

gh_urls() {
  curl -s -m 20 "$1" 2>/dev/null |
    jq -r --arg re "$2" '.[]? | select(.name|test($re;"i")) | .download_url // empty'
}

ubuntu_cache() {
  local cache="${GALLERY_DIR}/.cache-ubuntu" flat="${GALLERY_DIR}/.cache-ubuntu/flat"
  local deb base dir member f need=0
  mkdir -p "$cache" "$flat" || return 1

  for deb in "${UBUNTU_DEBS[@]}"; do
    [[ -d "$cache/${deb%%_*}" ]] || { need=1; break; }
  done

  if ((need)); then
    notify_wall "下载 Ubuntu 壁纸包" "第一次用，几十 MB"
    for deb in "${UBUNTU_DEBS[@]}"; do
      base="${deb%%_*}"
      dir="$cache/$base"
      [[ -d "$dir" ]] && continue
      mkdir -p "$dir" || continue
      curl -sL -m 600 -o "$dir/pkg.deb" "$UBUNTU_MIRROR/$deb" || { rm -rf "$dir"; continue; }
      member=$(ar t "$dir/pkg.deb" 2>/dev/null | grep '^data\.tar') || { rm -rf "$dir"; continue; }
      (cd "$dir" && ar p pkg.deb "$member" > data.tar) || { rm -rf "$dir"; continue; }
      case "$member" in
        *.xz) tar xJf "$dir/data.tar" -C "$dir" ;;
        *.zst) tar --zstd -xf "$dir/data.tar" -C "$dir" ;;
        *.gz) tar xzf "$dir/data.tar" -C "$dir" ;;
        *) tar xf "$dir/data.tar" -C "$dir" ;;
      esac || { rm -rf "$dir"; continue; }
      rm -f "$dir/pkg.deb" "$dir/data.tar"
    done
  fi

  ubuntu_flatten "$cache"
  f=$(ls -A "$flat" 2>/dev/null | head -1)
  [[ -n "$f" ]] || return 1
  printf '%s\n' "$flat"
}

# 把包里的图摊平到 flat/，waypaper 不递归子目录
ubuntu_flatten() {
  local cache="$1" flat="$1/flat" f i=0
  mkdir -p "$flat"
  while IFS= read -r f; do
    i=$((i + 1))
    ln -sf "$f" "$flat/$(printf '%03d' "$i")-$(basename "$f")"
  done < <(find "$cache" -path "$flat" -prune -o -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) -print)
}

gallery_url() {
  local src="$1" dir file type repo path
  type="${OPT_TYPE[$src]:-github}"
  repo="${OPT_REPO[$src]:-}"
  path="${OPT_PATH[$src]:-}"
  case "$type" in
  direct) printf '%s\n' "${OPT_URL[$src]}" ;;
  github)
    [[ -n "$repo" ]] || return 1
    gh_urls "$EP_GITHUB/$repo/contents/$path" '\.(jpe?g|png|webp)$' | pick_one
    ;;
  kdestore | kde_store)
    curl -s -m 25 "$EP_KDESTORE_API&page=$((RANDOM % 30 + 1))&format=json" |
      python3 -c "
import sys, json, random
try:
    d = json.load(sys.stdin)['data']
except Exception:
    sys.exit(1)
u = [c.get('downloadlink1') for c in d
     if (c.get('downloadname1') or '').lower().endswith(('.jpg', '.jpeg', '.png', '.webp'))]
print(random.choice(u)) if u else sys.exit(1)
" | pick_one
    ;;
  gnome)
    curl -s -m 20 "$EP_GNOME_API" |
      jq -r '.[].name | select(test("-d\\.(jxl|svg|png|jpe?g|webp)$";"i"))' |
      sed "s#^#$EP_GNOME_BASE#" |
      pick_one
    ;;
  kde)
    dir=$(curl -s -m 20 "$EP_KDE_API?per_page=100" |
      jq -r '.[] | select(.type=="tree") | .name' | pick_one) || return 1
    [[ -n "$dir" ]] || return 1
    file=$(curl -s -m 20 "$EP_KDE_API?path=${dir}/contents/images&per_page=20" |
      jq -r '.[].name | select(test("\\.(jxl|png|jpe?g|webp)$";"i"))' | pick_one) || return 1
    [[ -n "$file" ]] || return 1
    printf '%s\n' "${EP_KDE_BASE}/${dir}/contents/images/${file}"
    ;;
  *) return 1 ;;
  esac
}

ubuntu_pick() {
  local flat
  flat=$(ubuntu_cache) || die "Ubuntu 壁纸包下载失败"
  waypaper_pick "$flat"
}

gallery_pick() {
  local src="$1" best out ext u i tries="${BW_GALLERY_TRIES:-3}"
  local cache pick uext
  local -a ub=()

  # Ubuntu 的图打包在 deb 里，本地缓存后直接拉起 waypaper 挑
  if [[ "${OPT_TYPE[$src]:-}" == "ubuntu" ]]; then
    ubuntu_pick
    return 0
  fi

  local -a urls=()
  for ((i = 1; i <= tries; i++)); do
    u=$(gallery_url "$src") || continue
    [[ -n "$u" ]] && urls+=("$u")
  done
  ((${#urls[@]})) || die "拿不到 $src 的图"
  mkdir -p "$GALLERY_DIR"

  CAND_DIR="$GALLERY_DIR"
  # gitlab 对浏览器 UA 返回 406，只有 alcy 需要伪装
  if [[ "${OPT_TYPE[$src]:-}" == "direct" ]]; then CAND_UA=(-A "$UA"); else CAND_UA=(); fi
  fetch_candidates "${urls[@]}"
  best=$(pick_best_files "$GALLERY_DIR"/.cand-*) || die "下回来的不是图片"
  ext=$(ext_of_mime "$best")
  out="$GALLERY_DIR/${src}-$(date +%s).${ext}"
  mv -f "$best" "$out"

  case "$ext" in
  jxl)
    command -v djxl >/dev/null 2>&1 || die "没有 djxl，装 libjxl"
    djxl "$out" "${out%.jxl}.png" >/dev/null 2>&1 || {
      rm -f "$out"
      die "jxl 转换失败"
    }
    rm -f "$out"
    out="${out%.jxl}.png"
    ;;
  svg)
    command -v rsvg-convert >/dev/null 2>&1 || die "没有 rsvg-convert，装 librsvg"
    rsvg-convert -w 3840 -h 2160 "$out" -o "${out%.svg}.png" || {
      rm -f "$out"
      die "svg 转换失败"
    }
    rm -f "$out"
    out="${out%.svg}.png"
    ;;
  esac

  finish_image "$out" "$GALLERY_DIR" "$GALLERY_KEEP" "${OPT_LABEL[$src]:-$src}"
}

source_menu() {
  local im sel rc
  local n=0
  for k in "${OPT_ORDER[@]}"; do
    [[ "${OPT_KIND[$k]}" == "gallery" ]] && n=$((n + 1))
  done
  ((n)) || die "config.yaml 里还没启用任何来源，把对应几行的 # 去掉"
  im=$(im_state)
  im_english
  sel=$(
    for k in "${OPT_ORDER[@]}"; do
      [[ "${OPT_KIND[$k]}" == "gallery" ]] || continue
      printf '%s\t%s  · %s\n' "$k" "${OPT_LABEL[$k]}" "$k"
    done | fuzzel --dmenu --with-nth=2 --accept-nth=1 --no-sort \
      --prompt '来源 ' --mesg '官方壁纸来源，每次随机抽一张' \
      --width 40 --lines 9 \
      --override='key-bindings.prev=Up k Control+k' \
      --override='key-bindings.next=Down j Control+j'
  )
  rc=$?
  im_restore "$im"
  ((rc == 0)) || return 1
  [[ -z "$sel" ]] && return 1
  gallery_pick "$sel"
}

menu() {
  local im
  im=$(im_state)
  im_english
  MENU_OUT=$(
    {
      for k in "${OPT_ORDER[@]}"; do
        [[ "${OPT_MENU[$k]}" == "true" ]] || continue
        printf '%s\t%s  · %s\n' "$k" "${OPT_LABEL[$k]}" "$k"
      done
    } | fuzzel --dmenu \
      --with-nth=2 --accept-nth=1 --no-sort \
      --prompt '壁纸 ' --placeholder '选一个，或直接输入关键词' \
      --mesg 'j/k 移动 · enter 选定 · e 存到本地 · f 搜索' \
      --width 42 --lines 16 \
      --override='key-bindings.prev=Up k Control+k' \
      --override='key-bindings.next=Down j Control+j' \
      --override='key-bindings.custom-1=e' \
      --override='key-bindings.custom-2=f'
  )
  MENU_RC=$?
  im_restore "$im"
}

ask_keyword() {
  local im out
  im=$(im_state)
  im_english
  out=$(fuzzel --dmenu --prompt '关键词 ' --width 34 --lines 1 </dev/null)
  im_restore "$im"
  printf '%s' "$out"
}

run_option() {
  local name="$1" kw
  case "${OPT_KIND[$name]:-wallhaven}" in
  local) local_pick ;;
  online) online_pick ;;
  source) source_menu ;;
  search)
    kw=$(ask_keyword) || exit 0
    [[ -z "$kw" ]] && exit 0
    resolve_hosts
    fetch_apply "$(wh_query "" "$kw")"
    ;;
  gallery) gallery_pick "$name" ;;
  *)
    resolve_hosts
    fetch_apply "$(wh_query "$name")" "$name"
    ;;
  esac
}

run_key() { run_option "$1"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
  -p | --purity)
    [[ -n "${2:-}" ]] || die "缺 purity 值"
    PURITY="$2"
    shift 2
    ;;
  *) break ;;
  esac
done

case "${1:-}" in
-h | --help)
  usage
  exit 0
  ;;
--upscale)
  [[ -n "${2:-}" ]] && upscale_bg "$2" "${3:-0}"
  exit 0
  ;;
--save-current)
  save_current
  exit 0
  ;;
--url)
  gallery_url "${2:-}" 2>/dev/null
  exit 0
  ;;
  --list)
    for k in "${OPT_ORDER[@]}"; do
      printf '%-11s %-6s %s%s\n' "$k" "${OPT_KIND[$k]}" "${OPT_LABEL[$k]}" \
        "$([[ "${OPT_MENU[$k]}" == "true" ]] && echo "  (菜单)")"
    done
    exit 0
    ;;
"")
  MENU_OUT=""
  MENU_RC=1
  menu
  if ((MENU_RC == 10)); then
    save_current
    exit 0
  elif ((MENU_RC == 11)); then
    kw=$(ask_keyword) || exit 0
    [[ -z "$kw" ]] && exit 0
    resolve_hosts
    fetch_apply "q=$(encode "$kw")"
    exit 0
  fi
  ((MENU_RC == 0)) || exit 0
  [[ -z "$MENU_OUT" ]] && exit 0
  run_key "$(cut -f1 <<<"$MENU_OUT")"
  ;;
-s | --search)
  kw="${2:-}"
  [[ -z "$kw" ]] && kw=$(ask_keyword)
  [[ -z "$kw" ]] && exit 0
  resolve_hosts
  fetch_apply "q=$(encode "$kw")"
  ;;
*)
  [[ "$1" == anigirl ]] && set -- anime
  if [[ -n "${OPT_KIND[$1]:-}" ]]; then
    run_option "$1"
  else
    resolve_hosts
    fetch_apply "$(wh_query "" "$1")"
  fi
  ;;
esac
