# Vibo 项目代码分析报告

> 文档目的：通读 Vibo 项目源码后，对其设计哲学、整体架构、模块划分、关键功能与实现要点进行系统化梳理，便于后续阅读、维护与二次开发。
>
> 分析对象路径：`e:\Workspace\Vibo`
> 分析口径：源码快照（package.json 中标注 *"Public source snapshot of the Vibo core code"*），未包含构建配置与依赖声明。

---

## 一、项目定位与设计理念

### 1.1 一句话定位

> *"Less IDE, More Vibe — A minimal workbench for vibe coding."*

Vibo 是一个**面向 AI Agent 协作开发**的轻量级 Electron 工作台，为 Codex、Claude Code、OpenCode、Shell 等命令行型 AI 编码代理提供"项目优先、终端为中心"的统一入口。它**不是一个 IDE**，而是一种"克制版"工作环境：在终端周围补齐刚刚够用的功能（项目入口、会话流转、文件上下文、Git 浏览、SSH 远程），不做语言服务器、不做大型侧栏、不做插件生态。

### 1.2 核心价值主张（来源：[README.md](README.md)）

| 价值点 | 说明 |
| --- | --- |
| 项目优先启动器 | 启动即进入项目选择页，本地与 SSH 远程统一入口 |
| Agent 会话恢复 | 在项目主页中直接重入 Codex / Claude Code / OpenCode 历史会话，无需翻终端历史 |
| 一项目一窗口 | Tab、文件、会话、设置都绑定到单个项目窗口，避免多任务串扰 |
| 轻量 Hub | 用一个最小文件浏览面板替代沉重的侧栏迷宫 |
| 上下文可视化 | 只读 Git 历史 / 差异预览 / 最近活动，保持心流 |
| 远程一致性 | SSH 项目与本地项目体验完全对齐，不是"塞了个终端"那种附加品 |
| 项目级 Agent 偏好 | 每个项目都可设置默认 Agent、可见技能与覆盖项 |

### 1.3 哲学倾向

- **反 IDE**：以终端为根，文件浏览只是辅助；与 VS Code 这类"以文件为中心"的方案路线相反。
- **以 Agent 为一等公民**：Agent 不是插件，是核心模型。会话、技能、设置全都内建。
- **本地与远程对称**：远程 SSH 项目走完全相同的数据通道，避免"远程是个二等公民"的常见困境。
- **平静工作流（Calm UX）**：通过"一项目一窗口、最小化 UI、克制的功能集"传递专注感。

---

## 二、技术栈与整体架构

### 2.1 技术栈推断

> 注：源码快照中未包含 `package.json` 的 `dependencies` 字段、Vite 配置、TS 配置等构建相关文件，以下为基于源码导入与代码模式的推断。

- **运行框架**：Electron（清晰的 main / preload / renderer 三层）
- **UI 层**：React + TypeScript（`*.tsx` + JSX 模式）
- **构建工具**：Vite（推断自 `vite-env.d.ts` 与目录约定）
- **终端模拟**：xterm.js（前端）+ node-pty（主进程 PTY 包装）
- **代码编辑器**：CodeMirror 6（Hub 内文件预览/编辑）
- **配置校验**：Zod（[src/shared/schemas/](src/shared/schemas/) 目录中可见 schema 工厂）
- **国际化**：自研轻量字典（[src/shared/i18n/index.ts](src/shared/i18n/index.ts)），不引入大型 i18n 库
- **主题系统**：JSON 主题预设 + CSS 变量注入

### 2.2 分层架构图

```
┌──────────────────────────────────────────────┐
│             Renderer (React UI)              │
│   LauncherView · ProjectHomeView · Hub …     │
└─────────────────────┬────────────────────────┘
                      │ IPC（contextBridge）
┌─────────────────────▼────────────────────────┐
│        Preload (window.viboApp = ViboApi)    │
└─────────────────────┬────────────────────────┘
                      │ IPC（ipcChannels）
┌─────────────────────▼────────────────────────┐
│  Main Process · Services / Handlers / PTY    │
└─────────────────────┬────────────────────────┘
                      │ 引用
┌─────────────────────▼────────────────────────┐
│     Shared (contracts · domain · schemas)    │
└──────────────────────────────────────────────┘
```

### 2.3 顶层目录速览

| 路径 | 职责 |
| --- | --- |
| [src/main/](src/main/) | Electron 主进程：生命周期、窗口、IPC、服务层 |
| [src/preload/](src/preload/) | 预加载脚本：通过 `contextBridge` 暴露 `window.viboApp` |
| [src/renderer/](src/renderer/) | 渲染进程：React 应用、功能模块、主题 |
| [src/shared/](src/shared/) | 双进程共享：IPC 契约、领域模型、Zod schema、i18n、主题预设 |
| [site/](site/) | 项目官网静态资源（落地页 `index.html` + 截图） |

---

## 三、主进程（`src/main/`）深入剖析

### 3.1 启动流程

入口：[src/main/index.ts](src/main/index.ts) → 调用 `bootstrapApplication()`。

启动编排（[src/main/app/bootstrap.ts](src/main/app/bootstrap.ts)）按以下顺序进行：

1. 设置应用名 `Vibo`
2. `app.whenReady()` 等待 Electron 就绪
3. 初始化 `ConfigStore`，读取全局配置（`~/.vibo/config.json`、`recents.json`）
4. 根据 `AppConfig.locale` 同步主进程语言
5. 初始化 SSH 服务：`SshCommandRunner`、`SshConfigService`、`SshDirectoryBrowserService`
6. 初始化 Workspace 服务（本地 + SSH + 路由器）
7. 初始化 Agent 适配器：Claude Code、Codex、OpenCode、Shell
8. 初始化最近项目 / 最近会话服务
9. 初始化 Terminal Manager、Git 服务、Skills 发现服务
10. 注册 IPC 处理器（[src/main/ipc/register-ipc.ts](src/main/ipc/register-ipc.ts)）
11. 安装应用菜单（[src/main/app/application-menu.ts](src/main/app/application-menu.ts)）
12. 创建启动器窗口
13. 安装生命周期监听（`child-process-gone`、`activate`、`window-all-closed`）

`AppServices` 把上述全部服务组装为一个对象，作为 IPC 处理器的依赖容器（典型的"轻量依赖注入"模式）。

### 3.2 窗口管理

实现：[src/main/app/windows.ts](src/main/app/windows.ts)

- **三种窗口语境**（[src/shared/contracts/window.ts](src/shared/contracts/window.ts)）：
  - `launcher`：项目选择页（844×500，最小 784×440）
  - `settings`：设置窗口，单例（已存在则前置）
  - `project`：项目工作台窗口，每个项目一个
- **macOS 特别处理**：隐藏标题栏 + 红绿灯按钮位置 `(14, 13)`
- **窗口注册表**：以 `webContents.id` 为键缓存窗口与 `ProjectBootstrapData`，避免渲染进程重复请求引导数据
- **稳定性日志**：监听 `unresponsive` / `responsive` / `render-process-gone` 事件并记录

### 3.3 IPC 系统

#### 3.3.1 通道组织

[src/main/ipc/channels.ts](src/main/ipc/channels.ts) 定义了 60+ 通道，遵循 `领域:动作` 命名（如 `app:get-config`、`terminal:write-input`、`claude-code:resume-session`）。按领域分组：

- **窗口与配置**：`app:*`、`settings:*`
- **项目管理**：`project:*`、`recent-projects:*`
- **Agent 会话**：`claude-code:*`、`codex:*`、`opencode:*`、`shell:*`
- **Workspace 文件**：`workspace:*`
- **Terminal 会话**：`terminal:*`
- **Git 浏览**：`git:*`
- **Skills 发现**：`skills:*`
- **广播事件**：`menuCommand`、`appConfigUpdated`、`globalSkillsUpdated`

#### 3.3.2 Handler 注册

[src/main/ipc/register-ipc.ts](src/main/ipc/register-ipc.ts) 集中注册大约 50 个 `ipcMain.handle`，并在注册前 `removeHandler`，保证开发热更新时不会出现"通道已存在"错误。所有 handler 都仅做参数解包并委托给对应服务，体现了"瘦 handler、厚 service"的分层原则。

### 3.4 服务层（`src/main/services/`）

#### 3.4.1 Config（配置存储）

[src/main/services/config/config-store.ts](src/main/services/config/config-store.ts)

- 管理四类配置：全局 `AppConfig`、项目 `ProjectConfig`、项目 `ProjectUiState`（窗口布局）、最近项目记录
- 路径：
  - 全局：`~/.vibo/config.json`、`~/.vibo/recents.json`
  - 项目本地：`<project>/.vibo/config.json`、`<project>/.vibo/ui-state.json`
  - SSH 远程：缓存在 `~/.vibo/remote-cache/{host}/{path}/.vibo/`
- 使用 Zod schema 校验，支持迁移与 Agent 设置合并

#### 3.4.2 Projects（项目管理）

- [src/main/services/projects/project-service.ts](src/main/services/projects/project-service.ts)：本地/远程文件夹打开、引导数据装配、Capabilities 检测
- [src/main/services/projects/project-ref.ts](src/main/services/projects/project-ref.ts)：把路径转换为 `ProjectRef`（`LocalProjectRef | SshProjectRef` 联合类型），统一项目身份

```ts
type ProjectRef = LocalProjectRef | SshProjectRef
// LocalProjectRef: { kind:'local', displayName, locator:{kind:'path',path}, fingerprint }
// SshProjectRef:   { kind:'ssh',   displayName, locator:{kind:'ssh',host,remotePath,os}, fingerprint }
```

`fingerprint` 提供稳定标识，路径变化时仍能定位项目。

#### 3.4.3 Agents（Agent 适配）

目录：[src/main/services/agents/](src/main/services/agents/)

四个子目录对应四种 Agent：`claude/`、`codex/`、`opencode/`、`shell/`。每个适配器构造一个 `LaunchSpec`（命令、环境变量、cwd、脚本），交给 Terminal Manager 通过 PTY 启动。

辅助文件：

- [agent-activity.ts](src/main/services/agents/agent-activity.ts)：为 Claude Code 注入活动钩子覆盖、为 Codex 创建本地 `CODEX_HOME` 叠加层、为远程 Codex 生成 hook 安装命令。Agent 通过 OSC 9001 信号上报"工作中 / 等待输入"。
- [local-command-env.ts](src/main/services/agents/local-command-env.ts)：补全从 Finder 启动时缺失的 `PATH`（读取登录 shell 环境）。

#### 3.4.4 Recents（最近会话与项目）

目录：[src/main/services/recents/](src/main/services/recents/)

针对三种 Agent 各有一个**会话提供者**，从对应数据源读取项目的历史会话：

| 文件 | 数据源 |
| --- | --- |
| [claude-recent-session-provider.ts](src/main/services/recents/claude-recent-session-provider.ts) | `~/.claude/projects/*/*.jsonl` |
| [codex-recent-session-provider.ts](src/main/services/recents/codex-recent-session-provider.ts) | `~/.codex/state_5.sqlite` + `history.jsonl` |
| [opencode-recent-session-provider.ts](src/main/services/recents/opencode-recent-session-provider.ts) | `opencode session list --format json` 命令 |

聚合服务：

- [recent-sessions-service.ts](src/main/services/recents/recent-sessions-service.ts)：按项目过滤、合并三类 Agent 会话、生成项目主页卡片（按更新时间排序、分页）
- [recent-projects-service.ts](src/main/services/recents/recent-projects-service.ts)：维护 `~/.vibo/recents.json`，支持 pin / reveal / remove / 记录最近使用的 Agent
- [remote-session-utils.ts](src/main/services/recents/remote-session-utils.ts)：SSH 文件下载、目录列举、大小探测，用于远程会话发现

#### 3.4.5 Terminals（终端会话）

目录：[src/main/services/terminals/](src/main/services/terminals/)

- `TerminalManager`：会话生命周期编排（创建、写入、resize、关闭、改名），维护元数据（状态、cwd、启动时间、退出码）
- `LocalPtyExecutor`：node-pty 包装，统一 `TERM` / 终端名以兼容现代 shell 行编辑器与 autosuggestion
- `OutputBacklog`：有界环形缓冲（按字符数），用于渲染端重连时快照恢复

#### 3.4.6 Workspace（工作区文件）

目录：[src/main/services/workspace/](src/main/services/workspace/)

策略模式：`WorkspaceService` 接口 + `LocalWorkspaceService` / `SshWorkspaceService` 两实现 + `WorkspaceRouterService` 按 `ProjectRef.kind` 分发。

操作集合：列目录、读/写文本文件、创建/删除/重命名条目、文件类型分类（`text` / `image` / `unsupported`）、图片元信息（尺寸、MIME）。

> **限制**：远程图片预览暂未实现，SSH 路径下图片返回 `unsupported`。

#### 3.4.7 Git（只读 Git）

[src/main/services/git/project-git-service.ts](src/main/services/git/project-git-service.ts)

- 探测 Git 可用性与仓库状态，状态机：`ready` / `git_unavailable` / `not_repository` / `empty_repository`
- 只读操作：分页提交历史、单提交文件清单、文件统一 diff
- 不做写入操作（Vibo 哲学：不做 IDE）

#### 3.4.8 Skills（技能发现）

目录：[src/main/services/skills/](src/main/services/skills/)

- `SkillsLibraryService`：扫描全局 Skills 目录（Codex、Claude Code、OpenCode 默认位置）
- `ProjectSkillsService`：扫描项目 `.opencode/*` 等位置 + 全局技能聚合，按 Agent 分组返回 `{global, project}` 列表
- `skill-frontmatter.ts`：解析 SKILL.md 的 YAML frontmatter（名称、描述、allowedTools）

#### 3.4.9 SSH

目录：[src/main/services/ssh/](src/main/services/ssh/)

- `SshCommandRunner`：本地 `ssh` 客户端 spawn，默认 15s 超时，支持 batch 模式与 TTY 控制；自带 POSIX shell 引用与命令拼接工具
- `SshConfigService`：解析 `~/.ssh/config` 与 `Include` 指令，提取可用 host alias
- `SshDirectoryBrowserService`：远程主机连通性探测、远程目录浏览（用于选择项目路径）
- `SshLaunchBuilder`：构造远程 Shell / Codex / OpenCode / Claude Code 的启动规格

---

## 四、Preload 层（`src/preload/`）

[src/preload/api.ts](src/preload/api.ts) 与 [src/preload/index.ts](src/preload/index.ts)

通过 `contextBridge.exposeInMainWorld('viboApp', api)` 把约 80 个方法暴露给渲染进程。按域划分：

- **应用配置**：`getWindowContext` / `getAppConfig` / `updateAppConfig` / `openSettingsWindow`
- **项目管理**：`openProjectFolder` / `openRemoteProject` / `listSshHosts` / `probeSshHost` / `browseRemoteDirectories` / `getProjectBootstrap` / `updateProjectConfig` / `updateProjectUiState`
- **最近项目/会话**：`listRecentProjects` / `setRecentProjectPinned` / `removeRecentProject` / `revealRecentProject` / `openRecentProject` / `get*ProjectHomeData` / `resume*Session`
- **终端会话**：`create*Session` / `listTerminalSessions` / `writeTerminalInput` / `resizeTerminal` / `closeTerminalSession` / `renameTerminalSession` / `getTerminalSessionSnapshot` / `reportTerminalAgentActivity`
- **Workspace**：`listWorkspaceDirectory` / `readWorkspaceFile` / `writeWorkspaceFile` / 增删改查 / `revealWorkspaceEntry` / `resolveTerminalWorkspaceLink`
- **Git**：`getProjectGitData` / `getProjectGitCommitFiles` / `getProjectGitFileDiff`
- **Skills**：`getGlobalSkillsData` / `getProjectSkillsData`
- **事件订阅**：`onTerminalEvent` / `onMenuCommand` / `onAppConfigUpdated` / `onGlobalSkillsUpdated`

> 安全注意：Vibo 的 preload `sandbox` 设为 `false`（推断），以便启用 Node.js / PTY 等能力，对应代价是必须严格控制 contextBridge 暴露面。

---

## 五、渲染进程（`src/renderer/`）

### 5.1 顶层与路由

入口 [src/renderer/index.tsx](src/renderer/index.tsx) 装载 [AppRoot.tsx](src/renderer/app/AppRoot.tsx)，根据 `viboApp.getWindowContext()` 返回的窗口语境路由到三种主视图：

- `launcher` → `LauncherView`
- `settings` → `SettingsWindowView`
- `project` → `ProjectHomeView`

[i18n.tsx](src/renderer/app/i18n.tsx) 提供 `I18nProvider` + `tRenderer()`，与主进程语言保持同步。

[AppFeedbackBanner.tsx](src/renderer/app/AppFeedbackBanner.tsx) 提供全局错误/成功横幅。

### 5.2 功能模块（`features/`）

#### 5.2.1 Launcher（启动器）

[src/renderer/features/launcher/LauncherView.tsx](src/renderer/features/launcher/LauncherView.tsx)

- Vibo Logo + 标语欢迎页
- "Open Folder" / "Open Remote" 按钮
- 最近项目列表：显示名称、位置、最后打开时间；右键菜单可 Pin / Reveal / Remove
- "Settings" 按钮打开独立设置窗口

#### 5.2.2 Project Home（项目主页）

[src/renderer/features/project-home/ProjectHomeView.tsx](src/renderer/features/project-home/ProjectHomeView.tsx)
[src/renderer/features/project-home/ProjectHomeContent.tsx](src/renderer/features/project-home/ProjectHomeContent.tsx)

- 顶部：四个会话入口（New Codex / New Claude Code / New OpenCode / New Shell）
- 中部：可恢复历史会话卡片（按 Agent 分组、可折叠、分页 More）
- 底部：项目级 Agent 设置区（首选 Agent、技能可见性、覆盖项）
- `ProjectAgentSettingsSection.tsx` 处理与全局 Agent 配置的差量覆盖逻辑

#### 5.2.3 Hub（轻量项目浏览面板）

目录：[src/renderer/features/hub/](src/renderer/features/hub/)

两栏布局，左侧上半为文件树、下半为 Git 历史；右侧为文件预览/编辑或 Git Diff。

- `FileTree.tsx`：递归渲染、展开折叠、右键菜单、Material 图标主题、特殊处理 `.vibo/draft.md`（草稿置顶）
- `FilePreviewPane.tsx`：CodeMirror 6 文本编辑器，支持快捷键 `Cmd+S` 保存、`Cmd+F` 查找、`Option+Cmd+F` 替换、`Cmd+G` / `Control+G` 跳转行号、`Option+Z` 切换软换行；支持图片预览（尺寸、MIME）；不支持类型显示占位
- `GitHistorySection.tsx`：左下提交列表，可展开查看变更文件
- `GitDiffPreviewPane.tsx`：右侧统一 diff 只读预览
- `TreeContextMenu.tsx`：新建/重命名/删除等文件操作
- `codemirror-search-panel.ts`：自定义类 VS Code 搜索/替换面板

#### 5.2.4 Terminals（终端工作台）

目录：[src/renderer/features/terminals/](src/renderer/features/terminals/)

- `TerminalWorkspaceView.tsx`：工作台总编排，管理 Tab（Hub、Notes、文件 Tab、终端 Tab），按首选 Agent 创建/恢复会话；处理 `Cmd+Click` 跳转到文件 Tab
- `TerminalTabs.tsx`：顶部 Tab 栏，`+` 按钮悬停展开为四种 Agent 图标（顺序按首选 Agent）；快捷键 `Cmd+1~9`、`Cmd+Shift+[ / ]`、`Cmd+N`；Agent Tab 显示活动状态指示灯（工作中 / 等待输入）；文件 Tab 中段省略（前 16 + … + 后 16）+ 脏文件圆点
- `TerminalPane.tsx`：xterm.js 视口
- `terminal-runtime.ts`：每会话长生命周期 `TerminalSessionRuntime`（xterm 实例 + 有界快照 + 主题字体读取 + OSC 9001 解析）
- `workspace-tabs.ts`：Tab 状态模型（`FileTabState`、`WorkspaceTabDescriptor`、脏标）

#### 5.2.5 Settings（独立设置窗口）

目录：[src/renderer/features/settings/](src/renderer/features/settings/)

- `SettingsWindowView.tsx`：独立窗口容器，读写 `AppConfig`，向所有窗口广播配置变更，触发全局技能刷新
- `SettingsOverlay.tsx`：左侧导航（General / Appearance / Agents / Skills），主题预设卡片含色板与图标预览；代码字体输入与字号滑块
- `AgentSettingsSection.tsx`：全局 Agent 设置（Codex / Claude Code / OpenCode），可折叠
- `SkillsSettingsSection.tsx`：只读全局技能浏览，按 Agent 分组

### 5.3 主题与图标

#### 5.3.1 Appearance

[src/renderer/theme/appearance.ts](src/renderer/theme/appearance.ts)

`useDocumentAppearance()` 钩子做四件事：解析主题预设（内置或自定义） → 注入主题 token CSS 变量 → 注入代码字体与字号 → 注入终端调色板（与 xterm.js 共享）。

#### 5.3.2 主题预设

[src/renderer/theme/theme-preset-registry.ts](src/renderer/theme/theme-preset-registry.ts) 自动发现 [src/shared/theme-presets/](src/shared/theme-presets/) 下的 JSON 主题，支持继承（自定义可继承内置 `vibo-light` / `vibo-dark`）。

#### 5.3.3 全局样式

[src/renderer/theme/global.css](src/renderer/theme/global.css) 用语义化 CSS 变量定义 surface / border / text / typography 等基础样式，组件全部基于这些变量渲染。

#### 5.3.4 图标主题

[src/renderer/icons/icon-theme-registry.ts](src/renderer/icons/icon-theme-registry.ts) + [icons/assets/](src/renderer/icons/assets/) 提供 Material 图标集合与文件类型映射；[agent-branding.tsx](src/renderer/icons/agent-branding.tsx) 提供 Agent 品牌图标。

---

## 六、共享层（`src/shared/`）

### 6.1 IPC 契约（`contracts/`）

每个领域一个文件，专门定义 IPC 请求/响应类型：

| 文件 | 关键类型 |
| --- | --- |
| [project.ts](src/shared/contracts/project.ts) | `ProjectBootstrapData` / `ProjectCapabilities` / SSH 浏览请求 |
| [config.ts](src/shared/contracts/config.ts) | `AppConfig` / `ProjectConfig` / `ProjectUiState` 更新请求 |
| [terminal.ts](src/shared/contracts/terminal.ts) | `TerminalSessionRecord` / `TerminalEvent` / `TerminalSessionSnapshot` |
| [claude.ts](src/shared/contracts/claude.ts) / [codex.ts](src/shared/contracts/codex.ts) / [opencode.ts](src/shared/contracts/opencode.ts) | 三 Agent 的 ProjectHomeData / Resume 请求 |
| [git.ts](src/shared/contracts/git.ts) | `ProjectGitData` / `ProjectGitDiffPreview` |
| [skills.ts](src/shared/contracts/skills.ts) | `GlobalSkillsResponse` / `ProjectSkillsData` |
| [workspace.ts](src/shared/contracts/workspace.ts) | `WorkspaceTreeEntry` / `WorkspaceFileContent` |
| [recents.ts](src/shared/contracts/recents.ts) | `RecentProjectsResponse` 与 pin/remove 请求 |
| [menu.ts](src/shared/contracts/menu.ts) | `MenuCommand` 联合类型 |
| [window.ts](src/shared/contracts/window.ts) | `WindowContext` 联合 |

### 6.2 领域模型（`domain/`）

| 文件 | 类型 |
| --- | --- |
| [project.ts](src/shared/domain/project.ts) | `ProjectRef` 联合 + 工具函数 |
| [agent.ts](src/shared/domain/agent.ts) | `AgentId` = `'codex' \| 'claude_code' \| 'opencode' \| 'shell'`、`AGENT_IDS` 常量 |
| [terminal.ts](src/shared/domain/terminal.ts) | `TerminalSessionStatus` / `TerminalSessionActivity` |
| [skill.ts](src/shared/domain/skill.ts) | `GlobalSkillRecord` / `ProjectSkillRecord` / `SkillAgentId` |
| [launch.ts](src/shared/domain/launch.ts) | `LaunchSpec`（命令执行规格） |
| [git.ts](src/shared/domain/git.ts) | `GitCommitRecord` / `GitCommitFileRecord` |
| [config.ts](src/shared/domain/config.ts) | `AppConfig` / `ProjectConfig` / `AppAppearance` / 主题文件定义 |
| [draft.ts](src/shared/domain/draft.ts) | 草稿模型 |
| [file.ts](src/shared/domain/file.ts) | 文件元数据 |
| [recent-project.ts](src/shared/domain/recent-project.ts) | `RecentProjectRecord` |
| [session.ts](src/shared/domain/session.ts) | 会话抽象 |

### 6.3 Schemas / i18n / 主题预设

- [schemas/](src/shared/schemas/)：Zod 模式 + 工厂函数（默认值），支持配置迁移
- [i18n/index.ts](src/shared/i18n/index.ts)：`APP_LOCALES = ['zh-CN', 'en']`，参数化字符串、复数与日期格式化
- [theme-presets/](src/shared/theme-presets/)：`vibo-light.json` / `vibo-dark.json` + `registry.ts`

---

## 七、关键设计模式与决策

### 7.1 IPC 通道命名规范

`<domain>:<action>` 强制收敛，避免通道命名冲突；契约驱动开发（先 `contracts/`，后实现两端）。

### 7.2 一项目一窗口

不做 Tab MDI，避免跨项目串扰。`ProjectBootstrapData` 按 `webContents.id` 缓存，避免重复读取。

### 7.3 项目身份抽象

`ProjectRef` 联合类型让"本地路径"与"SSH 主机+远端路径"在 UI 与服务层都可统一处理。`fingerprint` 提供路径变化时的稳定身份。

### 7.4 工作区策略模式

`WorkspaceService` 接口 + 本地/SSH 双实现 + 路由器：远程支持只是另一种实现，UI 与上层调用零分支。

### 7.5 Terminal 长生命周期 Runtime

xterm.js 实例与会话同生共死，跨 React 重渲染保留滚动条与 selection。配合主进程的有界 backlog，可在窗口重启时恢复"近况"。

### 7.6 OSC 9001 协议

Vibo 自定义协议，Agent 在 PTY 输出中嵌入 `vibo-agent-activity:{working|waiting_input}` 由渲染端解析，转化为状态指示灯。这是与现有 Agent 工具非侵入式集成的关键技巧。

### 7.7 主题驱动 UI

所有颜色、字体均通过 CSS 变量驱动，xterm.js 与 CodeMirror 也读取同一组 token，做到"换主题立即生效，不需重启"。

### 7.8 配置广播

设置窗口修改配置后，主进程通过 `appConfigUpdated` 事件广播给所有项目窗口，渲染端订阅并重新计算 appearance。

---

## 八、典型数据流：恢复一个 Codex 会话

```
ProjectHomeContent (Renderer)
   │ 用户点击 "Resume Codex"
   ▼
window.viboApp.resumeCodexSession({ sessionId, projectPath })
   │ via contextBridge
   ▼
ipcChannels.resumeCodexSession (Main)
   │
   ▼
TerminalManager.resumeSession(sessionId)
   │
   ├── CodexRecentSessionProvider.readRecentSession(...)
   │      └── 本地或 SSH 读取 ~/.codex/state_5.sqlite + history.jsonl
   │
   ├── 构造 LaunchSpec（cwd / env / 启动脚本，含 agent-activity hook）
   │
   └── LocalPtyExecutor 或 SSH 隧道启动 shell
          │
          ▼
TerminalEvent 通过 IPC 推送回渲染端
          │
          ▼
TerminalSessionRuntime → xterm.js 渲染输出 + 解析 OSC 9001 状态
```

---

## 九、配置文件全景

| 路径 | 内容 |
| --- | --- |
| `~/.vibo/config.json` | 全局应用配置（主题、字体、语言、Agent 默认设置） |
| `~/.vibo/recents.json` | 最近项目列表（含 pin、`lastUsedAgent`、`lastOpenedAt`） |
| `~/.vibo/remote-cache/<host>/<path>/.vibo/` | SSH 项目的本地配置缓存 |
| `<project>/.vibo/config.json` | 项目级配置（首选 Agent、技能可见性、覆盖项） |
| `<project>/.vibo/ui-state.json` | 项目窗口布局（侧栏宽度、Git 区域高度等） |
| `<project>/.vibo/draft.md` | 项目草稿（Notes Tab 对应文件） |

---

## 十、限制、注意点与潜在 TODO

### 10.1 已知限制

1. **远程图片预览未实现**：SSH workspace 对图片返回 `unsupported`
2. **构建基础设施缺失**：源码快照不含 `electron-builder`、Vite、TS 配置文件，也未声明 `dependencies`，**直接 `npm install` 无法运行**，需自行补全构建链
3. **终端历史有界**：backlog 为环形缓冲，过早的输出会被丢弃
4. **同一项目仅可一窗口**：再次从最近项目打开同项目会复用已存在窗口
5. **CodeMirror undo 不持久化**：关闭文件 Tab 后 undo 历史丢失

### 10.2 设计权衡注意

1. **Preload 非 sandbox**：为支持 PTY/SSH 等能力关闭沙箱，需谨慎控制 contextBridge 暴露面，避免渲染端 XSS 利用主进程能力
2. **窗口生命周期**：窗口关闭即清除注册表项，再次打开会重新引导（性能可接受但需注意状态丢失）
3. **主题继承未做循环检测**：自定义主题继承链若存在环，可能导致解析栈溢出
4. **语言切换**：部分 i18n 字符串只在启动时确定，切换语言可能需重启应用

### 10.3 推断中的 TODO

- 远程图片预览
- 测试用例（源码中未见 `*.test.ts` / `*.spec.ts`）
- React 错误边界
- 日志/遥测体系
- 代码分割与懒加载
- 快捷键自定义 UI
- 项目级技能启用/禁用 UI

---

## 十一、源码质量信号

**正向**

- 每个目录均有 `README.md` 阐述意图，文档纪律好
- 命名一致：`*-service.ts`、`*-provider.ts`、`*-adapter.ts` 模式清晰
- 强类型贯穿前后端，IPC 契约阻止序列化偏差
- "瘦 IPC handler、厚 Service"分层，业务逻辑可单元测试（虽然当前未见测试）

**待提升**

- 缺少自动化测试
- 缺少 React 错误边界与全局错误上报
- 日志层薄（推断仅 console）
- 未见性能监测/Trace 工具

---

## 十二、模块速查表

| 域 | 路径 | 主要类/组件 |
| --- | --- | --- |
| 启动编排 | [src/main/app/](src/main/app/) | `bootstrapApplication` / `createLauncherWindow` / `createProjectWindow` / `installApplicationMenu` |
| IPC 桥接 | [src/main/ipc/](src/main/ipc/) · [src/preload/](src/preload/) | `ipcChannels` / `ViboApi` / `registerIpcHandlers` |
| 项目 | [src/main/services/projects/](src/main/services/projects/) | `ProjectService` / `toProjectRef` |
| Agents | [src/main/services/agents/](src/main/services/agents/) | `Claude/Codex/OpenCode/ShellLaunchBuilder` / `agent-activity` |
| 最近 | [src/main/services/recents/](src/main/services/recents/) | `RecentProjectsService` / `RecentSessionsService` / 三个 Provider |
| 终端 | [src/main/services/terminals/](src/main/services/terminals/) | `TerminalManager` / `LocalPtyExecutor` / `OutputBacklog` |
| Workspace | [src/main/services/workspace/](src/main/services/workspace/) | `Local/SshWorkspaceService` / `WorkspaceRouterService` |
| Git | [src/main/services/git/](src/main/services/git/) | `ProjectGitService` |
| Skills | [src/main/services/skills/](src/main/services/skills/) | `SkillsLibraryService` / `ProjectSkillsService` |
| SSH | [src/main/services/ssh/](src/main/services/ssh/) | `SshCommandRunner` / `SshConfigService` / `SshLaunchBuilder` |
| Config | [src/main/services/config/](src/main/services/config/) | `ConfigStore` |
| Launcher UI | [src/renderer/features/launcher/](src/renderer/features/launcher/) | `LauncherView` |
| Project Home | [src/renderer/features/project-home/](src/renderer/features/project-home/) | `ProjectHomeView` / `ProjectHomeContent` / `ProjectAgentSettingsSection` |
| Hub | [src/renderer/features/hub/](src/renderer/features/hub/) | `HubView` / `FileTree` / `FilePreviewPane` / `GitHistorySection` / `GitDiffPreviewPane` |
| Terminals | [src/renderer/features/terminals/](src/renderer/features/terminals/) | `TerminalWorkspaceView` / `TerminalTabs` / `TerminalPane` / `TerminalSessionRuntime` |
| Settings | [src/renderer/features/settings/](src/renderer/features/settings/) | `SettingsWindowView` / `SettingsOverlay` / `AgentSettingsSection` / `SkillsSettingsSection` |
| 主题 | [src/renderer/theme/](src/renderer/theme/) · [src/shared/theme-presets/](src/shared/theme-presets/) | `useDocumentAppearance` / `theme-preset-registry` |
| 共享契约 | [src/shared/contracts/](src/shared/contracts/) | 各域请求/响应类型 |
| 共享领域 | [src/shared/domain/](src/shared/domain/) | `ProjectRef` / `AgentId` / `LaunchSpec` 等 |
| 共享 schema | [src/shared/schemas/](src/shared/schemas/) | Zod 校验模式 |
| i18n | [src/shared/i18n/index.ts](src/shared/i18n/index.ts) | 字典 + 格式化 |

---

## 十三、关键入口文件清单

- 主进程入口：[src/main/index.ts](src/main/index.ts)
- 启动编排：[src/main/app/bootstrap.ts](src/main/app/bootstrap.ts)
- 渲染入口：[src/renderer/index.tsx](src/renderer/index.tsx)
- 根组件：[src/renderer/app/AppRoot.tsx](src/renderer/app/AppRoot.tsx)
- Preload：[src/preload/index.ts](src/preload/index.ts) · [src/preload/api.ts](src/preload/api.ts)
- IPC 通道：[src/main/ipc/channels.ts](src/main/ipc/channels.ts)
- 配置存储：[src/main/services/config/config-store.ts](src/main/services/config/config-store.ts)
- 终端管理：[src/main/services/terminals/terminal-manager.ts](src/main/services/terminals/terminal-manager.ts)
- 项目身份：[src/main/services/projects/project-ref.ts](src/main/services/projects/project-ref.ts)
- 主题运行时：[src/renderer/theme/appearance.ts](src/renderer/theme/appearance.ts)
- 终端工作台：[src/renderer/features/terminals/TerminalWorkspaceView.tsx](src/renderer/features/terminals/TerminalWorkspaceView.tsx)
- Hub 视图：[src/renderer/features/hub/HubView.tsx](src/renderer/features/hub/HubView.tsx)

---

## 十四、总结

Vibo 是一个**主张鲜明、架构克制、工程素质良好**的 Electron 项目：

1. **主张**：以 Agent 为中心、以终端为根、以"一项目一窗口"为骨架，反 IDE 但不反工程。
2. **架构**：典型 Electron 三层 + 共享层；契约驱动 IPC、策略模式抽象本地/远程、CSS 变量驱动主题、长生命周期终端 Runtime。
3. **工程**：强类型 + Zod 校验 + 模块化服务层 + 每目录 README，源码可读性高。
4. **不足**：源码快照缺失构建链与依赖声明、缺少自动化测试、远程图片预览待补、错误处理与遥测较薄弱。

如果要在此基础上扩展，建议优先：

- 补全构建配置（vite-electron-plugin 或自研）与 `dependencies`
- 引入测试框架（Vitest 适合此规模）+ 关键 Service 的单元测试
- 完善远程图片支持与远程终端心跳/重连
- 添加 React 错误边界与最小化诊断日志

---

> 本报告基于 2026-04-29 时间点的源码快照分析，文件路径与行号引用以仓库当前内容为准。
