# background-select

给 Wayland 桌面用的壁纸挑选脚本：一个 fuzzel 菜单，管住本地图、在线随机图、
wallhaven 分类搜索、还有各个发行版的官方壁纸。

针对 niri + awww + waypaper + fuzzel 这套环境写的，其他 Wayland 合成器只要
有 awww、waypaper、fuzzel 也能用。

## 版本

| 版本   | 文件                     | 说明                                       |
| ------ | ------------------------ | ------------------------------------------ |
| v1.0.0 | `background-select.bash` | 第一版，纯 bash + jq                       |
| v2.0.0 | `background-select`      | 第二版，Python 3 + PyYAML，配置直接读 YAML |

两版行为一致，v2 不再需要 jq / yq，配置也更灵活。选一个装就行。

## 依赖

基础：

```
awww  waypaper  fuzzel  curl  file  imagemagick
```

v1 额外要 `jq`、`yq`（读 YAML）。v2 只要 `python3` 和 `python-yaml`。

按需：

- `libjxl`（djxl）—— GNOME / KDE 官方源是 jxl 格式
- `librsvg`（rsvg-convert）—— 部分官方源是 svg
- `waifu2x-ncnn-vulkan` —— 图不够大时后台放大，可通过全局分辨率限制规避。
- `ar`、`tar` —— Ubuntu 的壁纸包解压

## 安装

```bash
install -Dm755 background-select ~/.config/scripts/background-select
install -Dm644 config.example.yaml ~/.config/background-select/config.yaml
```

装 bash 版就把第一行的文件名换成 `background-select.bash`。

## 配置

配置文件 `~/.config/background-select/config.yaml`（v1 也读这个路径），
`BW_CONFIG` 可以指到别处。默认只有四项启用，其余都注释掉了 ——
**把那一块每行开头的 `#` 删掉就启用**，注释是紧贴 `#` 写的，删掉后缩进正好对。

```yaml
global:
  tags: [] # 全局 tag，拼到每个查询里
  categories: "111" # 111=general+anime+people，010=只有动漫
  purity: "100" # 100=SFW  010=sketchy  001=NSFW
  min_resolution: 2560x1440
  ratio: 16x9
  sort: sorting=random
  online_sources: # online 轮询的随机图接口
    - https://rimg.zhuqiy.top/api/random?type=pc
  endpoints: # 官方源用到的接口，换镜像改这里
    github: https://api.github.com/repos
  ubuntu_debs: # Ubuntu 壁纸包
    - ubuntu-wallpapers-noble_24.04.2_all.deb
```

每个选项支持：

| 字段         | 含义                                                               |
| ------------ | ------------------------------------------------------------------ |
| `label`      | 菜单里显示的名字                                                   |
| `kind`       | `local` / `online` / `source` / `search` / `wallhaven` / `gallery` |
| `menu`       | 是否出现在 fuzzel 主菜单，false 就只能在命令行用                   |
| `tags`       | wallhaven 关键词，会追加到全局 tag 后面，重复的以选项为准          |
| `categories` | wallhaven 分类                                                     |
| `sort`       | wallhaven 排序，比如 `sorting=favorites&order=desc`                |
| `atleast`    | 最低分辨率，比全局更严格时用                                       |

官方源写在 `source.sources` 下面，每个源一个 `type`：

| type                          | 需要的字段                             |
| ----------------------------- | -------------------------------------- |
| `github`                      | `repo`、`path`                         |
| `gnome` / `kde` / `kde_store` | 用 global.endpoints 里的接口           |
| `ubuntu`                      | 用 global.ubuntu_mirror 和 ubuntu_debs |
| `direct`                      | `url`，直接一张图                      |

## 用法

```bash
background-select                # fuzzel 菜单
background-select local          # waypaper 挑本地图
background-select online         # 在线随机动漫
background-select source         # 从官方源里选一个
background-select anime          # wallhaven 预设
background-select landscape      # 其他预设同理
background-select "pixel art"    # 不是预设名就当关键词搜
background-select -s "cloud sky" # 显式搜索
background-select -p 110 thing   # 指定 purity
background-select --list         # 列出所有选项
```

菜单里：

- `j` / `k` 上下移动，回车选定
- `e` 把当前壁纸存进本地池；当前这张本来就是本地收藏时，再按一次就是取消收藏
- `f` 输入关键词搜索

## 它做的事

1. 候选并行下载一批（在线源 4 张、官方源 3 张，可用 `BW_ONLINE_TRIES`、
   `BW_GALLERY_TRIES` 调），挑分辨率最高的那张用。
2. 上墙：`awww img`，然后后台跑 `matugen-update.sh`、
   `niri_set_overview_blur_dark_bg.sh`、刷新 kitty 配色。
3. 图不够宽（默认 1920）就后台放大：质量模式走 waifu2x，快速模式走 ImageMagick。
4. 每个池子只留最近 N 张，旧的自动清掉。

## 环境变量

| 变量                                    | 默认                                      | 说明                       |
| --------------------------------------- | ----------------------------------------- | -------------------------- |
| `BW_CONFIG`                             | `~/.config/background-select/config.yaml` | 配置文件                   |
| `BW_LOCAL_DIR`                          | `~/Pictures/Wallpapers`                   | 本地池                     |
| `BW_KEEP`                               | 60                                        | wallhaven 池保留张数       |
| `BW_ONLINE_KEEP`                        | 40                                        | 在线池保留张数             |
| `BW_GALLERY_KEEP`                       | 40                                        | 官方源池保留张数           |
| `BW_ONLINE_TRIES`                       | 4                                         | 在线候选数                 |
| `BW_GALLERY_TRIES`                      | 3                                         | 官方源候选数               |
| `BW_UPSCALE`                            | 1920                                      | 低于这个宽度才放大         |
| `BW_UPSCALE_MODE`                       | `quality`                                 | `quality` / `fast` / `off` |
| `BW_MIN_RES` / `BW_RATIO` / `BW_PURITY` |                                           | 覆盖配置里的同名项         |

## 坑

- `wallhaven.cc` 可能被 DNS 污染，脚本用 DoH 查真实 IP 再 `--resolve` 固定住。
- GitLab 上的壁纸源对浏览器 UA 返回 406，脚本下载时用 curl 默认 UA。
- waypaper 会把 `--folder` 写回自己的 config.ini，脚本用完会还原，
  不然本地池会被官方源的目录顶掉。

  License: MIT
