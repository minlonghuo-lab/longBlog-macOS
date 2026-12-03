# longBlog macOS

[![Build macOS DMG](https://github.com/minlonghuo-lab/longBlog-macOS/actions/workflows/macos.yml/badge.svg)](https://github.com/minlonghuo-lab/longBlog-macOS/actions/workflows/macos.yml)

面向 longBlog 站点维护者的原生 macOS 客户端。使用 GitHub 登录后，可在 Mac 上管理文章、终端留言、公开说说与站点配置。

当前构建版本为 **0.2.4**，支持 macOS 14 及以上，提供 Apple Silicon / Intel 通用 DMG。macOS 26 及以上使用系统 Liquid Glass 控件，较早版本沿用系统控件和半透明材质。安装包采用 ad-hoc 签名。

- [安装包与预览版](https://github.com/minlonghuo-lab/longBlog-macOS/releases)
- [Actions 构建及产物](https://github.com/minlonghuo-lab/longBlog-macOS/actions/workflows/macos.yml)
- [安装和首次配置](docs/INSTALL.md)
- iOS 来源：[minlonghuo-lab/longBlog-iOS](https://github.com/minlonghuo-lab/longBlog-iOS)（与 iOS 本地优先缓存、暂存撤销与凭据策略对齐）

打开下载的 DMG，将 `longBlog.app` 拖入「应用程序」，然后从「应用程序」启动。首次使用点击「使用 GitHub 登录」。同一站长账号关联文章、站点配置、留言与说说。

## 实际界面

以下截图由当前 SwiftUI / AppKit 客户端渲染，使用演示内容。

![macOS 仪表盘，显示公开文章和说说计数、终端留言、友链与部署状态](docs/screenshots/dashboard.png)

![macOS 说说工作区，使用原生分段控件切换公开列表和归档](docs/screenshots/memos.png)

[历史设计稿](docs/design/README.md)

窗口、菜单栏和分段控件使用 SwiftUI / AppKit。Objective-C 业务层通过统一管理网关访问文章、说说和留言服务。文章编辑器使用 `NSTextView`，阅读器在 `WKWebView` 内离线渲染 Markdown、数学公式、Mermaid 和提示块。

## 五个工作区与核心能力

### 仪表盘

从站点 RSS 统计已公开发布的文章，汇总公开说说、终端留言和友链，同时显示最新提交、线上构建与 HTTPS 证书状态。

### 留言

侧栏数字显示进行中的会话数。近期会话及消息会缓存到本机，再次打开时先显示缓存并增量同步。聊天右上角的信封可查看访客是否填写邮箱，回复发送前需要确认。

### 文章

本地 Markdown 包、列表/详情/阅读/纯编辑/分栏实时预览、文件附件、草稿和已发布筛选、从 GitHub 同步。

- 复用 `LBMdStore`：按篇目录、附件映射、同步基线和未决事务。
- 暂存发布/下架后集中审阅，一次原子提交多个变化；Git ref 更新为 `force:false`。
- **安全删除边界**：仅本地草稿（且不在待提交队列中）允许确认后直接在本机删除并清理文章目录与附件；已发布文章必须先「暂存下架」并提交到远端转为草稿后才可删除。
- 冲突、账号/仓库变更和结果不明时保留恢复信息，不强推、不自动重放发布。
- 实际内容快照决定脏状态，切换阅读/编辑/分栏预览或移动光标不误标为未保存。
- 阅读器常驻复用同一文档，支持「暖纸 / 深色 / 自动」纸色即时切换，切篇与切板块复用阅读器。

默认本地目录位于独立 Application Support 路径，也可选择外部文件夹（如 iCloud `longNotes`）。首次同步前请备份；客户端操作会真正修改所选目录与已配置的远端内容仓库。

### 说说

「公开」和「已归档」两栏均只显示公开说说。编辑器可设置可见性，保存为登录可见或仅自己可见后，记录会从公开列表移除。登录与账号隔离由管理网关及本机缓存实现。

- **附件本地预取与多媒体预览**：同步列表后在后台下载附件原件，单个文件上限为 32 MiB，超限或空间不足时会报告缓存失败。时间线卡片展示本地降采样实底缩略图（图片、视频首帧、PDF 首页），详情区提供附件画廊，点击可在内置玻璃浮层中缩放看图、多图切换、播放音视频或使用 Quick Look 预览文档。图片菜单提供保存、发送和复制。
- **两段式安全删除**：「时间线」说说先归档，「已归档」说说支持二次确认后从服务端永久删除并清理本地缓存。
- 支持范围以实现的 `/api/v1/user/me`、`/api/v1/memo`、数字 ID、`rowStatus` 和 `resourceList` 为准。

### 站点配置

从 GitHub 读取 `.env`，按分组编辑、关键词筛选、标识修改项，基于基准 SHA 校验冲突并在显式确认后提交到站点内容仓库 `main`。未修改行与注释保持原有字节；写入配置与站点部署上线相互独立。

### AI 辅助、快捷键指南与菜单栏面板

- **AI 写作辅助**：文章编辑器内生成/润色摘要、润色正文、从文末续写。配置自己的 HTTPS OpenAI-compatible 接口与模型；请求前明确告知发送内容，结果预览后手动应用。
- **快捷键指南（`⌘/`）、状态坞与菜单栏快捷面板**：点击右上角 `?` 或按 `⌘/` 打开分类快捷键指南；左侧底部状态坞集成仓库状态、连接设置与深浅色切换；窗口支持自由缩放及 `⌃⌘Z` / 双击标题栏铺满屏幕（保留菜单栏与程序坞）；菜单栏面板支持查看未读留言与待提交计数或快速新建草稿。

具体已实现路径与移植差异见 [UI 移植记录](docs/UI-PORT.md)、[业务层移植记录](docs/CORE-PORT.md)、[阅读器边界](docs/READER-PORT.md)。

首次拉取文章和说说时显示百分比。断网或重启后复用已落盘的文件和附件，未完成的单个文件会重新请求。之后按变化更新内容。

## 快捷键

| 快捷键 | 操作 |
| --- | --- |
| `⌘/` | 显示或隐藏快捷键指南浮层 |
| `⌘N` / `⌘⇧N` | 新建文章 / 写说说 |
| `⌘E` | 切换阅读 / 编辑 |
| `⌘⌥R` / `⌘⌥E` / `⌘⌥P` | 阅读 / 仅编辑 / 编辑 + 实时预览 |
| `⌘\` | 显示或隐藏左侧导航栏 |
| `⌃⌘Z` | 窗口铺满屏幕 / 还原默认尺寸（非系统全屏空间） |
| `⌘S` | 保存 / 审阅配置修改 |
| `⌘⇧P` | 审阅待提交文章 |
| `⌘F` | 搜索当前列表（编辑器内为文内查找） |
| `⌘R` | 刷新当前工作区 |
| `⌘1`–`⌘5` | 切换工作区 |
| `⌘,` | 个人设置 |

编辑器格式：`⌘B` 粗体、`⌘I` 斜体、`⌘⇧X` 删除线、`⌘⇧C` 行内代码、`⌘K` 链接、`⌘⇧I` 图片、`⌘⌥1–3` 标题、`⌘'` 引用、`⌘⇧8/7/9` 无序/有序/任务列表、`⌘⇧K` 代码块、`⌘⌥T` 表格、`⌘⌥M` 公式。截图可直接粘贴，文件可拖入编辑器作为附件。

## 构建与 DMG

### GitHub Actions（推荐）

`push main`、Pull Request 和手动 `workflow_dispatch` 均触发 `.github/workflows/macos.yml`：

1. `macos-15` runner，核对 Xcode/Swift 工具链。
2. Python/JavaScript 边界回归；无运行时 npm/SPM 依赖。
3. 清空对象产物，分别为 `arm64` 和 `x86_64` 完整编译，`lipo` 验证双架构。
4. 执行原生业务 fixture 与 AI 端点 fixture（不访问私人服务）。
5. 资源/许可完整性检查、ad-hoc 签名核验、`hdiutil` 生成并校验 DMG。
6. 启动真实原生窗口，生成仪表盘冒烟截图。
7. 上传 DMG + SHA256，以及供验收的 `.app.zip` 与截图。

带 `v*` 标签的构建成功后发布 **GitHub 预览 Release**；普通构建的产物保留 30 天，下载 Actions artifact 通常需要登录 GitHub。预览 Release 的 DMG 可公开下载。

### 本地 Mac

安装 Xcode（含 Command Line Tools）、Python 3、ripgrep，然后在仓库根目录运行：

```sh
python3 -m unittest discover -s tests -p 'test_*.py' -v
bash scripts/build.sh
bash scripts/test_reader.sh
open build/longBlog.app
```

`scripts/build.sh` 会自动执行双架构编译、`CoreFixtures`（业务与缓存断言）、`EditorFixtures`（5 万字语法高亮基准）与 `AIEndpointFixtures`（19 项离线边界校验），并输出 `build/longBlog-0.2.4-universal.dmg` 与 `build/SHA256SUMS.txt`。可设置非秘密参数 `VERSION`、`GITHUB_RUN_NUMBER`；构建无需任何后端 Token、签名证书或 Apple ID。

## 安全与验收边界

- 独立 Bundle ID 为 `com.huowenlong.longblog.macos`。升级后会清理此 App 的旧 GitHub、留言和 Memos 凭证。若系统拦截删除，可在「个人设置」授权清理并重试。
- 当前为非 App Sandbox 桌面应用；选择目录不是隔离整个进程权限的安全沙盒。阅读器仍单独执行路径/导航限制（`O_NOFOLLOW`、符号链接逃逸拦截与严格 CSP）。
- GitHub 统一登录会话和可选 AI 服务的 API Key 保存在 macOS 登录钥匙串。
- WKWebView 使用临时数据存储、CSP、内容清洗及受控资源 scheme；外部 HTTPS 链接只在用户点击时交给系统。
- 本仓库不包含真实服务凭据、后端、自动部署服务或第三方远程脚本。
- CI 不是端到端私人服务验收：没有使用用户数据执行文章发布、留言回复、Memos 编辑/删除或 `.env` 提交。

## 来源与许可

见 [NOTICE.md](NOTICE.md)。保留上游权利与第三方阅读器/字体许可，不擅自给没有统一许可证的上游代码换许可证。

## iCloud Drive 草稿同步

先在 iCloud Drive 创建一个专用文件夹，例如「longBlog 草稿」。在 iPhone 和 Mac 分别进入「个人设置 → iCloud 同步 → 选择文件夹」，从系统选择器选择同一个文件夹，并让两端使用同一个博客仓库。App 会记住各设备的文件夹授权。更换设备或授权失效时，重新选择原来的文件夹即可。

已保存的文章草稿和附件首先写入本机工作区，然后才将副本同步到文件夹。双端同时编辑时保留冲突副本。未点保存的编辑恢复记录保存在本机。打开 App 会补同步，iOS 的后台运行由系统安排。若只需暂时停止同步，可在设置中关掉「同步文章草稿」。

文件夹由用户通过系统选择器授权，现有安装签名流程即可使用，无需注册专用 iCloud 容器或开通 Apple 开发者会员。

如果源码项目放在 iCloud Drive 内，可将 LONG_BLOG_BUILD_DIR 指向专用本机临时目录，以便签名时避开文件提供方为 App 包添加的 Finder 元数据。
