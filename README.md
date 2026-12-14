# background-select

给 Wayland 桌面用的壁纸挑选脚本：一个 fuzzel 菜单，管住本地图、在线随机图、
wallhaven 分类搜索、还有各个发行版的官方壁纸。

针对 niri + awww + waypaper + fuzzel 这套环境写的，其他 Wayland 合成器只要
有 awww、waypaper、fuzzel 也能用。

## 版本

| 版本   | 文件                     | 说明                                       |
| ------ | ------------------------ | ------------------------------------------ |
| v1.0.0 | `background-select.bash` | 旧版，纯 bash + jq                         |
| v2.0.0 | `background-select`      | 推荐版，Python 3 + PyYAML，配置直接读 YAML |

**推荐使用 Python 版。** bash 版保留作参考，不再与 Python 版同步；临时 tag、候选画廊、
新版收藏命名和 Ubuntu 缓存修复都只在 Python 版中提供。Python 版不需要 jq / yq。

## 依赖

基础：

```
awww  waypaper  fuzzel  curl  file  imagemagick
```

v1 额外要 `jq`、`yq`（读 YAML）。v2 只要 `python3` 和 `python-yaml`。
`-l` 候选画廊还需要 waypaper 支持 `--config-file`、`--state-file` 和
`--backend none`（已在 waypaper 2.9 上验证）。

按需：

- `libjxl`（djxl）—— GNOME / KDE 官方源是 jxl 格式
- `librsvg`（rsvg-convert）—— 部分官方源是 svg
- `waifu2x-ncnn-vulkan` —— 图不够大时后台放大，可通过全局分辨率限制规避。
- `ar`、`tar` —— Ubuntu 的壁纸包解压

## 安装

首次安装 Python 版：

```bash
install -Dm755 background-select ~/.config/scripts/background-select
install -Dm644 config.example.yaml ~/.config/background-select/config.yaml
```

升级时只替换脚本，**不要再次覆盖已有的 `config.yaml`**：

```bash
install -Dm755 background-select ~/.config/scripts/background-select
```

装旧 bash 版就把第一行的文件名换成 `background-select.bash`。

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
  search_candidates: 9 # -l/--list 展示的搜索候选数量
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
| `ubuntu`                      | 用 `global.endpoints.ubuntu_mirror` 和 `global.ubuntu_debs` |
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
background-select -s "cloud sky"        # 显式搜索，自动选一张
background-select -s "cloud --night -l" # 临时 tag + 缩略图候选
background-select -p 110 thing          # 指定 purity
background-select --list                # 列出所有选项
```

菜单里：

- `j` / `k` 上下移动，回车选定
- `e` 把当前壁纸存进本地池；当前这张本来就是本地收藏时，再按一次就是取消收藏
- `f` 输入关键词搜索

收藏文件命名为 `tag-时间-id.扩展名`，例如 `cloud-night-20261214-153000-abc123.jpg`。
预设使用预设名作为 tag，搜索使用本次关键词、临时 tag 和全局 tag；在线随机、官方图库和
Ubuntu 也有各自来源名。来源信息保存在本地池的 `.background-select-images.json`，
后台放大后的图片也会继承它。旧图片没有元数据时会按文件名推断；旧的
`local-时间.扩展名` 收藏仍可正常识别和取消。

搜索文字支持两个附加语法：

- `--tag`：只给本次搜索追加临时 tag，例如 `cloud --night --minimal`；不会写回 YAML。
- `-l` / `--list`：用 waypaper 展示候选缩略图（默认 9 张），选中后才下载原图并上墙；
  不带它时仍自动挑选当前结果页中宽度最高的一张。

例如 `cloud --night -l`。顶层的 `background-select --list` 仍是列出预设，
只有搜索文字里的 `--list/-l` 表示候选图片。列表模式取当前结果页的前 N 个有效候选，
并行下载缩略图；选中后才下载对应原图，直接关闭画廊则不改变壁纸。

候选画廊使用每次运行独立的 waypaper 配置、状态文件和临时目录，并设置
`backend=none`、`--no-post-command`：不会先把缩略图设成壁纸，不会修改 waypaper
主配置，也不会重复执行 matugen 等后处理。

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
| `BW_UBUNTU_MIRROR`                      |                                           | 覆盖 Ubuntu 镜像地址       |
| `BW_LOCAL_DIR`                          | `~/Pictures/Wallpapers`                   | 本地池                     |
| `BW_KEEP`                               | 60                                        | wallhaven 池保留张数       |
| `BW_ONLINE_KEEP`                        | 40                                        | 在线池保留张数             |
| `BW_GALLERY_KEEP`                       | 40                                        | 官方源池保留张数           |
| `BW_ONLINE_TRIES`                       | 4                                         | 在线候选数                 |
| `BW_GALLERY_TRIES`                      | 3                                         | 官方源候选数               |
| `BW_SEARCH_CANDIDATES`                  | 9                                         | 搜索候选缩略图数量         |
| `BW_UPSCALE`                            | 1920                                      | 低于这个宽度才放大         |
| `BW_UPSCALE_MODE`                       | `quality`                                 | `quality` / `fast` / `off` |
| `BW_MIN_RES` / `BW_RATIO` / `BW_PURITY` |                                           | 覆盖配置里的同名项         |

## 坑

- `wallhaven.cc` 可能被 DNS 污染，脚本用 DoH 查真实 IP 再 `--resolve` 固定住。
- GitLab 上的壁纸源对浏览器 UA 返回 406，脚本下载时用 curl 默认 UA。
- Ubuntu 分支使用 waypaper 的 `--folder` 时，会先备份再还原主配置，避免污染默认本地池；
  搜索候选画廊则完全使用独立配置，不走备份/恢复流程。
- Ubuntu 的 `flat/` 是脚本管理的符号链接目录，每次打开都会重建，自动清除旧链接并
  跳过失效图片；不要把它当作手动存图目录。

## 许可证

MIT
