# Claude Code 绿色版说明

## 目标
- 资源、对话历史、配置、自定义数据全部保存在绿色版目录
- 全局命令仅保留系统入口
- Agent 使用主机完整环境（不重定向 HOME/USERPROFILE）

## 最新特性 (2025-02-19 更新)

### 1. 智能路由与模型配置 (CCR)
- **默认模型**: 接入阿里云 DashScope `qwen3.5-plus`，支持 1M 上下文，处理日常对话与代码任务。
- **思考模式**: 配置 SiliconFlow `GLM-5` 作为思考模型，支持深度推理。
- **长上下文优化**: 阈值调整为 **100k tokens**，智能切换长上下文模式。
- **多模态支持**: 完整支持图片/文件输入。

### 2. 极速启动体验
- **新增全局快捷指令 `cc`**:
  - 在任意终端输入 `cc` 即可启动环境。
  - 自动后台启动/检测 CCR 服务。
  - 自动拉起 Claude Code 界面。
- **智能端口检测**:
  - 启动脚本 (`claude.cmd` / `cc.cmd`) 自动读取 `settings.json` 配置。
  - 动态检测代理服务端口存活状态，告别硬编码端口检查。

### 3. 系统精简
- **CLI 瘦身**: 移除 `ccr` 中冗余的 `ui`, `preset`, `code` 命令，专注于路由核心功能。
- **脚本清理**: 删除过时的 `ccr.cmd`，统一使用 `cc` 或 `claude` 入口。

## 高级配置

### 思考模式 (Thinking Mode) 配置
CCR 支持通过配置 `ReasoningTransformer` 来启用和定制思考模式。这允许您针对不同供应商（如 DashScope）注入特定的参数。

在 `.ccr/config.json` 中配置：

```json
{
  "name": "dashscope",
  // ... 其他配置
  "transformer": {
    "use": [
      // 启用 reasoning 转换器，并注入 extra_body 参数
      ["reasoning", { 
        "extra_body": { 
          "enable_thinking": true 
        } 
      }]
    ]
  }
}
```

- **extra_body**: 定义的对象会被合并到发送给供应商的请求 Body 中。
- **使用场景**: 当特定供应商（如阿里云 DashScope）需要非标准的参数（如 `enable_thinking`）来开启思考模式时使用。
- **隔离性**: 该配置仅对当前 Provider 生效，不会影响其他供应商。

## 使用方式
1. 将整个绿色版目录拷贝到新电脑
2. 在绿色版目录中打开 PowerShell 执行：

```powershell
.\setup.ps1
```

如不希望写入用户 PATH，可使用：

```powershell
.\setup.ps1 -NoPersistPath
```

### 快速启动
推荐使用新版快捷指令（需先运行 setup）：
```powershell
cc
```

## 会发生什么
- 用户目录 C:\Users\<用户名>\.claude 会联接到 绿色版\.claude
- 生成系统入口 C:\Users\<用户名>\.local\bin\claude.cmd 和 cc.cmd
- 用户 PATH 仅保留系统入口所需目录：C:\Users\<用户名>\.local\bin
- 每次执行都会清理上次生成的用户目录残留并重建

## 验证
```powershell
claude --version
```

确认联接：
```powershell
dir C:\Users\<用户名>\.claude
```

## 目录与入口说明
- 绿色版主程序：D:\Code\ClaudeCode\claude.exe
- 系统入口目录：C:\Users\<用户名>\.local\bin
- 用户数据联接：C:\Users\<用户名>\.claude → 绿色版\.claude

## 回退
在系统环境变量中移除：
- C:\Users\<用户名>\.local\bin
