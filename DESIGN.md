# Claude Code Router 绿色版重构设计文档

## 背景
已将claude code制作为绿色版(见`setup.ps1`，`cc.cmd`)，现在需要加入CCR项目提供的路由功能，一并构成个性化coding agent绿色版项目。过往采用的liteLLM路由方案已废弃

## 目标与边界
- 目标：将 Claude Code Router（CCR）改造为绿色版，配置与日志不落用户主目录，支持便携目录迁移；在不破坏个人配置的前提下追踪上游更新；保留 CCR 的三档模型路由能力；新增上下文解析与导出能力。
- 边界：不改 Claude Code 本体；CCR 的核心路由逻辑沿用现有实现，仅做“路径与数据目录”重构与“上下文解析器”增强；不使用 GUI，仅通过修改 `config.json` 与 CLI 命令完成映射调整。

## 需求规格说明（完整）
- 仅保留一个设置脚本：`setup.ps1`，用于复制后在任意 Windows 环境执行完成初始化。
- 绿色版一切数据目录自包含：Claude Code 的 `.claude` 与 CCR 的 `.ccr` 全部位于绿色版根目录内。
- CCR 运行仅依赖 CLI 与 `config.json`，不使用 GUI 与预设安装流程。
- CCR 配置路径通过 `CCR_HOME` 重定向，禁止写入 `~/.claude-code-router`。
- CC 请求劫持仅通过环境变量覆盖 `ANTHROPIC_BASE_URL`，不修改 CC 二进制或源代码。->note:此项是最佳方案吗？对于ccr如何劫持cc的请求，以及我们将要采取的方式，还需要讨论
- CCR 源码目录为已 fork 的仓库 `git@github.com:EdgarZhong/claude-code-router.git`，保留 `upstream` 用于追更。
- 上游更新不得破坏个人配置与数据目录，配置必须与源码彻底解耦。
- CCR 保留原生路由能力：default、background、think、longContext、webSearch 等场景规则。
- 上下文解析器必须输出“模型可见上下文”与“模型输出内容”，并做密钥与授权信息脱敏。
- 所有文档与示例暂时仅面向 Windows 运行环境。

## 绿色版原则
- 绿色版目录自包含：配置、日志、预设、状态文件都落在绿色版目录内。
- 与系统解耦：不依赖用户主目录 `~/.claude` 与 `~/.claude-code-router`。
- 可迁移：复制整个目录即可在新机器运行。
- 可追更：CCR 仓库可安全拉取上游更新，不影响个人配置。

## 目录规划
- 根目录：`D:\Code\ClaudeCode\`（示例）
- CCR 源码目录：`D:\Code\ClaudeCode\claude-code-router\`
- CCR 绿色数据目录：`D:\Code\ClaudeCode\.ccr\`
- CCR 子目录结构：
  - `config.json`：核心配置文件
  - `presets\`：预设目录
  - `logs\`：路由日志与上下文日志
  - `state\`：运行状态与 PID
  - `exports\`：上下文导出文件

## 项目骨干目录结构
```text
D:\Code\ClaudeCode\
├─ .claude\                       # Claude Code 运行数据目录（绿色版内）
├─ .ccr\                          # CCR 绿色数据目录
│  ├─ config.json                 # CCR 核心配置文件
│  ├─ presets\                    # 可选预设目录（本项目不使用）
│  ├─ logs\                       # 路由日志与上下文日志
│  ├─ state\                      # 运行状态与 PID
│  └─ exports\                    # 上下文导出文件
├─ claude-code-router\            # CCR 源码仓库（已 fork）
│  ├─ packages\                   # 核心功能与 CLI 代码
│  ├─ docs\                       # CCR 文档站点源码与文档
│  ├─ examples\                   # 预设示例文件（非 config.json 示例）
│  ├─ blog\                       # 项目博客与原理说明
│  ├─ README.md                   # 英文说明
│  └─ README_zh.md                # 中文说明
├─ setup.ps1                      # 唯一设置脚本（复制即用）
├─ cc.cmd                         # 系统入口脚本
├─ DESIGN.md                      # 设计与规格文档
└─ README.md                      # 绿色版说明
```

## CCR 与 CC 对接方式
- CCR 启动本地服务，提供 `/v1/messages` 入口供 CC 使用。
- CC 通过 `.claude/settings.json` 配置文件中的 `ANTHROPIC_BASE_URL` 指向 CCR，完成对接。
- CC 内置三档（haiku/sonnet/opus）通过 CCR 路由配置映射到任意供应商模型。

## 配置与路由设计
### 配置文件（JSON5）
> 说明：CCR 支持 JSON5，因此允许注释并保持可读性。

```json5
{
  // CCR 监听地址，绿色版默认仅本机访问
  "HOST": "127.0.0.1",
  // CCR 监听端口
  "PORT": 3456,
  // 是否开启日志
  "LOG": true,
  // 日志等级
  "LOG_LEVEL": "info",
  // API 超时时间（毫秒）
  "API_TIMEOUT_MS": 600000,
  // 供应商列表，每个供应商定义接口与模型
  "Providers": [
    {
      // 供应商名称（唯一标识）
      "name": "siliconflow",
      // 上游接口地址
      "api_base_url": "https://api.siliconflow.cn/v1/chat/completions",
      // 密钥可使用环境变量占位
      "api_key": "$SILICONFLOW_API_KEY",
      // 可用模型列表
      "models": ["zai/Pro/zai-org/GLM-5"]
    }
  ],
  // 路由映射规则
  "Router": {
    // 默认路由模型（CC 未触发特殊场景时使用）
    "default": "siliconflow,zai/Pro/zai-org/GLM-5",
    // 后台任务（haiku 触发）映射模型
    "background": "siliconflow,zai/Pro/zai-org/GLM-5",
    // 思考模式映射模型
    "think": "siliconflow,zai/Pro/zai-org/GLM-5",
    // 长上下文阈值
    "longContextThreshold": 60000,
    // 长上下文映射模型
    "longContext": "siliconflow,zai/Pro/zai-org/GLM-5",
    // 网络搜索映射模型
    "webSearch": "siliconflow,zai/Pro/zai-org/GLM-5"
  }
}
```

### 路由映射解释
- `default`：相当于 CC 的“默认模型档位”（sonnet/opus 未触发特殊场景时）。
- `background`：只要 CC 选择了 haiku（或请求中包含 haiku），即会触发该路由。
- `think`：当请求包含 thinking 参数时触发。
- `longContext`：上下文长度超过阈值触发。
- `webSearch`：请求内使用 web_search 工具时触发。

## 绿色版路径重构策略
### 核心原则
- CCR 不再强依赖 `~/.claude-code-router`。
- 所有路径由绿色版根目录衍生。

### 方案 A：新增环境变量 CCR_HOME（已选）
- 在启动脚本中设置 `CCR_HOME=D:\Code\ClaudeCode\.ccr`。
- CCR 内部读取 `CCR_HOME` 并覆盖默认 `HOME_DIR`。
- 影响范围：共享常量、CLI、Server、Preset 与日志路径。

## 上游更新与个人配置隔离
### 原则
- 个人配置只存在于绿色版数据目录。
- CCR 源码保持可追更新，配置不与源码混合。

### 更新流程（示意）
```powershell
# 进入 CCR 源码目录
Set-Location "D:\Code\ClaudeCode\claude-code-router"
# 拉取上游最新变更
git pull upstream main
# 返回绿色版根目录
Set-Location "D:\Code\ClaudeCode"
```

### 风险控制
- 任何本地改动使用独立补丁或独立分支保存。
- 配置文件不放入仓库，避免被更新覆盖。

## 上下文解析器需求
### 目标
- 解析 CC 发出的请求体，提取纯上下文（system + messages + tools）。
- 可导出为 Markdown 与 JSON。
- 自动脱敏密钥与授权头。

### 存储结构
- 日志路径：`D:\Code\ClaudeCode\.ccr\logs\requests.jsonl`
- 导出路径：`D:\Code\ClaudeCode\.ccr\exports\`

### 导出格式示例（Markdown）
每次请求导出为一个 Markdown 文件，文件名格式为 `{yyyyMMdd-HHmmss}-{请求ID}.md`。
导出文件包含请求上下文，分段展示模型可见内容和模型返回内容。
```markdown
<!------请求体（喂给模型的context）------>
<!-- {缓存块标题} -->


<!------模型输出内容（模型返回的内容）------>
<think>
// 模型thinking content
</think>
// 模型最终回复内容
```

## CCR 启动与绿色版联动
### 启动脚本示例
```powershell
# 设置绿色版根目录
$GreenRoot = "D:\Code\ClaudeCode"
# 设置 CCR 绿色数据目录
$env:CCR_HOME = "$GreenRoot\.ccr"
# 设置 CCR 配置文件路径
$env:CONFIG_PATH = "$env:CCR_HOME\config.json"
# 启动 CCR 服务
ccr start
```

## 计划与步骤
1. 路径重构：引入 `CCR_HOME` 与 `CONFIG_PATH`，统一控制配置与日志目录。
2. 绿色版打包：调整启动脚本，确保 CCR 数据落在绿色版目录。
3. 上下文解析器：在请求入口处记录上下文日志，新增导出命令。
4. 追更机制：建立 `upstream` 远程与本地补丁流程，验证更新不会覆盖配置。

## 验证要点
- 在任意路径启动，配置与日志均落在绿色版目录。
- 更新 CCR 源码后，配置不丢失、服务可正常启动。
- CC 内 `/model` 切换三档能正确映射到自定义供应商模型。
- 上下文导出内容完整且已脱敏。

