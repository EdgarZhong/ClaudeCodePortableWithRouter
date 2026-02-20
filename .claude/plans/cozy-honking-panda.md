# 账本切换功能 - 修正计划

> 创建日期：2026-02-19
> 状态：待实施
> 优先级：高

---

## 一、背景与目标

### 1.1 原始需求

实现移动模式下账本切换功能：
- 点击 `[CHOOSE_LEDGER]` 按钮打开二级面板
- 每个账本对应一个 `.pixelbill.json` 文件
- 使用 `ledgers.json` 索引管理多账本
- 支持创建、切换、删除账本

### 1.2 核心问题

**现状**：`LedgerService` 同时负责账本索引管理和账本内容管理，职责不清

**导致的问题**：
1. 无法正确处理外部文件变化（用户手动导入/删除账本文件）
2. 索引与文件系统状态可能不一致
3. 初始化逻辑分散，`MobileApp` 和 `LedgerService` 各自调用 `getAutoDirectoryHandle()`

### 1.3 设计目标

1. **职责分离**：决策层（Manager）与执行层（Service）分离
2. **文件同步**：初始化/打开切换器时自动同步索引与实际文件
3. **健壮性**：正确处理文件丢失、JSON 损坏等边界情况
4. **存储位置**：`ledgers.json` 存入 APP 沙箱目录（非 Documents）

### 1.4 存储位置约定

| 文件 | 存储位置 | 说明 |
|------|----------|------|
| `ledgers.json` | APP 沙箱目录 | 账本索引，应用内部管理，用户不可见 |
| `*.pixelbill.json` | `Documents/PixelBill/` | 账本数据文件，用户可手动管理 |

**沙箱目录获取方式**：
- Android: `Directory.AppData` 或 `Directory.Data`
- Web (开发模式): mock 层自动处理路径映射

---

## 二、模块边界与职责

### 2.1 架构图

```
┌─────────────────────────────────────────────────────────────┐
│                     LedgerManager                            │
│  （决策层 / 资源管理者）                                      │
│─────────────────────────────────────────────────────────────│
│  • 管理 ledgers.json 索引                                    │
│  • 扫描文件系统，同步索引与实际状态                           │
│  • 检查账本文件存在性                                        │
│  • 决定：加载现有账本 or 创建 default 账本                      │
│  • 决定：是否需要重启 LedgerService                           │
│  • 提供账本句柄给 LedgerService                               │
└─────────────────────────────────────────────────────────────┘
                              ↓ 调用
┌─────────────────────────────────────────────────────────────┐
│                     LedgerService                            │
│  （执行层 / 内容管理者）                                      │
│─────────────────────────────────────────────────────────────│
│  • 接收 Manager 提供的账本句柄                                │
│  • 读取/解析账本 JSON 内容                                     │
│  • JSON 损坏时的修复/重建                                     │
│  • 水合 Arbiter、恢复交易、一致性检查                         │
│  • 管理交易状态、分类决策                                     │
└─────────────────────────────────────────────────────────────┘
```

### 2.2 LedgerManager 职责

**文件**：`src/core/services/LedgerManager.ts`

**核心职责**：
1. **目录管理**：
   - 获取/创建 `Documents/PixelBill/` 目录（账本数据文件）
   - 获取 APP 沙箱目录（`ledgers.json` 索引文件）
2. **索引管理**：读取/写入/修复 `ledgers.json`（位于沙箱目录）
3. **文件同步**：扫描 `.pixelbill.json` 文件，同步索引与实际状态
4. **存在性检查**：检查指定账本文件是否存在
5. **决策逻辑**：
   - 首次启动 → 创建索引，创建 default 账本
   - 索引存在，active 账本存在 → 加载 active 账本
   - 索引存在，active 账本丢失 → fallback 到 default
   - default 账本也丢失 → 创建新的 default 账本
6. **生命周期控制**：决定何时重启 `LedgerService`

**对外接口**：
```typescript
export class LedgerManager {
  // 初始化（执行文件同步）
  init(): Promise<void>;

  // 获取账本列表（返回同步后的列表）
  listLedgers(): Promise<LedgerMeta[]>;

  // 切换账本（返回是否需要重启 Service）
  switchLedger(ledgerName: string): Promise<boolean>;

  // 创建账本（返回是否需要重启 Service）
  createLedger(name: string): Promise<boolean>;

  // 删除账本（返回是否需要重启 Service）
  deleteLedger(ledgerName: string): Promise<boolean>;

  // 获取当前激活的账本名称
  getActiveLedgerName(): string;

  // 获取 LedgerService 实例
  getLedgerService(): LedgerService;
}
```

### 2.3 LedgerService 职责（重构后）

**文件**：`src/core/services/LedgerService.ts`

**核心职责**：
1. **内容加载**：从 Manager 提供的句柄读取账本 JSON
2. **内容修复**：JSON 损坏时的修复逻辑
3. **状态管理**：管理交易列表、分类状态
4. **业务逻辑**：分类决策、数据导入、导出

**移除的代码**：
- `ledgerDirHandle` 属性
- `setLedgerDirectory()` 方法
- `listLedgers()` 方法
- `switchLedger()` 方法
- `createLedger()` 方法
- `deleteLedger()` 方法
- `getActiveLedger()` 方法
- `sanitizeLedgerName()` 方法

**保留的代码**：
- `loadFromHandle(handle: StorageHandle)` - 从指定句柄加载账本
- `restart(handle: StorageHandle)` - 重启服务（清空状态，重新加载）
- `getState()`, `subscribe()` - 状态管理
- `updateCategory()`, `setUserNote()`, `setVerification()` - 业务方法
- `ingestParsedData()`, `reloadMemory()` - 数据导入

---

## 三、核心逻辑链

### 3.1 文件同步逻辑（关键！）

**调用时机**：
1. `LedgerManager.init()` - 应用启动时
2. `LedgerManager.listLedgers()` - 打开切换器前（确保显示最新状态）

**目录管理**：
- 账本数据文件（`*.pixelbill.json`）：`Documents/PixelBill/`
- 索引文件（`ledgers.json`）：APP 沙箱目录

**同步流程**：

```
┌──────────────────────────────────────────────────────────┐
│ syncIndexWithFiles()                                      │
│                                                          │
│ 1. 扫描 Documents/PixelBill/下所有 .pixelbill.json 文件     │
│    → actualFiles: LedgerMeta[]                            │
│                                                          │
│ 2. 读取沙箱目录中的 ledgers.json 索引                        │
│    → index: LedgerIndex                                   │
│    → 失败则创建默认索引                                    │
│                                                          │
│ 3. 移除孤儿记录（索引中有但文件不存在）                     │
│    → 用户可能手动删除了文件                               │
│                                                          │
│ 4. 添加新发现的文件（文件存在但索引中没有）                 │
│    → 用户可能手动导入了账本                               │
│                                                          │
│ 5. 确保 default 存在                                        │
│    → 文件不存在则创建                                     │
│    → 文件存在但索引中没有则添加                           │
│                                                          │
│ 6. 检查 active 账本                                         │
│    → 不存在则 fallback 到 default                            │
│                                                          │
│ 7. 写入更新后的索引到沙箱目录                              │
└──────────────────────────────────────────────────────────┘
```

**代码结构**：

```typescript
private async syncIndexWithFiles(): Promise<void> {
  // 1. 扫描实际文件 (Documents/PixelBill/)
  const actualFiles = await scanForLedgerFiles(this.ledgerDirHandle);

  // 2. 读取索引 (沙箱目录)
  const indexHandle = await this.getLedgersIndexHandle(true); // 沙箱目录
  let index: LedgerIndex;
  try {
    index = await readLedgersIndex(indexHandle);
  } catch {
    index = { ledgers: [], activeLedger: 'default' };
  }

  // 3. 构建文件名集合
  const actualFileNames = new Set(actualFiles.map(f => f.fileName));

  // 4. 移除孤儿记录
  const beforeCount = index.ledgers.length;
  index.ledgers = index.ledgers.filter(l => actualFileNames.has(l.fileName));
  if (index.ledgers.length !== beforeCount) {
    console.log('[LedgerManager] Removed orphaned ledger records');
  }

  // 5. 添加新发现的文件
  const existingNames = new Set(index.ledgers.map(l => l.name));
  for (const file of actualFiles) {
    if (!existingNames.has(file.name)) {
      index.ledgers.push(file);
      console.log('[LedgerManager] Found new ledger file:', file.name);
    }
  }

  // 6. 确保 default 存在
  const hasDefault = index.ledgers.some(l => l.name === 'default');
  if (!hasDefault) {
    const defaultExists = actualFiles.some(f => f.name === 'default');
    if (!defaultExists) {
      // 创建 default 账本文件
      const newDefaultHandle = await getLedgerFileHandle(
        this.ledgerDirHandle, 'default', true
      );
      await writeMemoryFile(newDefaultHandle, DEFAULT_MEMORY);
    }
    // 添加 default 到索引
    const defaultFile = actualFiles.find(f => f.name === 'default') || {
      name: 'default',
      fileName: 'default.pixelbill.json',
      createdAt: new Date().toISOString(),
      lastOpenedAt: new Date().toISOString()
    };
    index.ledgers.unshift(defaultFile);
  }

  // 7. 检查 active 账本
  const activeExists = index.ledgers.some(l => l.name === index.activeLedger);
  if (!activeExists) {
    console.warn('[LedgerManager] Active ledger not found, falling back to default');
    index.activeLedger = 'default';
  }

  // 8. 写入索引
  await writeLedgersIndex(indexHandle, index);
}
```

### 3.2 初始化流程

```
┌──────────────────────────────────────────────────────────┐
│ 1. LedgerManager.init()                                   │
│    - 获取 Documents/PixelBill 目录                           │
│    - 调用 syncIndexWithFiles()                            │
│    - 获取 activeLedger 名称                                │
└──────────────────────────────────────────────────────────┘
                              ↓
┌──────────────────────────────────────────────────────────┐
│ 2. 获取 active 账本句柄                                      │
│    - handle = getLedgerFileHandle(activeLedger)           │
└──────────────────────────────────────────────────────────┘
                              ↓
┌──────────────────────────────────────────────────────────┐
│ 3. LedgerService.loadFromHandle(handle)                   │
│    - 读取账本 JSON 内容                                      │
│    - JSON 解析失败则重建                                    │
│    - 水合 Arbiter                                           │
│    - 恢复交易                                               │
│    - 通知 UI 更新                                           │
└──────────────────────────────────────────────────────────┘
```

### 3.3 切换账本流程

```
┌──────────────────────────────────────────────────────────┐
│ 1. LedgerManager.switchLedger(name)                       │
│    - 读取 ledgers.json                                      │
│    - 验证账本存在                                          │
│    - 更新 activeLedger                                    │
│    - 返回 true (需要重启)                                  │
└──────────────────────────────────────────────────────────┘
                              ↓
┌──────────────────────────────────────────────────────────┐
│ 2. 获取目标账本句柄                                         │
│    - handle = getLedgerFileHandle(name)                   │
└──────────────────────────────────────────────────────────┘
                              ↓
┌──────────────────────────────────────────────────────────┐
│ 3. LedgerService.restart(handle)                          │
│    - 清空当前状态                                           │
│    - 从新句柄加载账本                                       │
│    - 通知 UI 更新                                           │
└──────────────────────────────────────────────────────────┘
```

### 3.4 创建账本流程

```
┌──────────────────────────────────────────────────────────┐
│ 1. LedgerManager.createLedger(name)                       │
│    - 验证名称（中文/字母/数字/下划线，≤50 字符）             │
│    - 检查是否重名                                          │
│    - 创建账本文件（写入 DEFAULT_MEMORY）                    │
│    - 添加记录到 ledgers.json                               │
│    - 更新 activeLedger 到新账本                             │
│    - 返回 true (需要重启)                                  │
└──────────────────────────────────────────────────────────┘
                              ↓
┌──────────────────────────────────────────────────────────┐
│ 2. LedgerService.restart(handle)                          │
└──────────────────────────────────────────────────────────┘
```

### 3.5 删除账本流程

```
┌──────────────────────────────────────────────────────────┐
│ 1. LedgerManager.deleteLedger(name)                       │
│    - 禁止删除 default                                       │
│    - 删除账本文件                                           │
│    - 从 ledgers.json 移除记录                               │
│    - 如果删除的是 active，更新 activeLedger=default         │
│    - 返回 true (需要重启，如果删除的是当前账本)             │
└──────────────────────────────────────────────────────────┘
                              ↓ (如果需要重启)
┌──────────────────────────────────────────────────────────┐
│ 2. LedgerService.restart(handle)                          │
└──────────────────────────────────────────────────────────┘
```

---

## 四、实施内容

### 4.1 新增文件

**`src/core/services/LedgerManager.ts`** - 约 300 行

**核心方法**：
- `constructor()` - 获取 LedgerService 单例
- `init()` - 初始化入口
- `syncIndexWithFiles()` - 文件同步（核心逻辑）
- `listLedgers()` - 获取账本列表
- `switchLedger()` - 切换账本
- `createLedger()` - 创建账本
- `deleteLedger()` - 删除账本
- `getActiveLedgerName()` - 获取当前账本名
- `getLedgerService()` - 获取 Service 实例

**沙箱目录管理**：
- 使用 `Directory.AppData` 或 `Directory.Data` 获取沙箱目录
- `ledgers.json` 存储在沙箱目录中
- 账本数据文件（`*.pixelbill.json`）存储在 `Documents/PixelBill/`

### 4.2 修改文件

**`src/core/services/LedgerService.ts`**：
- 移除所有账本索引管理代码（约 300 行）
- 移除 `ledgerDirHandle`, `currentLedgerName` 属性
- 移除 `setLedgerDirectory()`, `listLedgers()`, `switchLedger()`, `createLedger()`, `deleteLedger()`, `getActiveLedger()`, `sanitizeLedgerName()` 方法
- 保留并简化 `loadFromHandle(handle)` 方法
- 新增 `restart(handle)` 方法

**`src/views/MobileApp.tsx`**：
- 导入 `LedgerManager`（单例）
- 移除 `loadLedgers`, `handleSwitchLedger`, `handleCreateLedger`, `handleDeleteLedger` 中对 `LedgerService` 的直接调用
- 改为调用 `LedgerManager.getInstance().xxx()`
- 移除独立的 `initLedgerDirectory` useEffect
- 添加 `useEffect` 调用 `LedgerManager.init()`

**`src/hooks/useAppLogic.ts`**（可能需要）：
- 如果 `handleInitLedger` 涉及账本初始化，改为调用 `LedgerManager`

### 4.3 无需修改的文件

- `src/components/mobile/LedgerSwitcher.tsx` - UI 组件，逻辑不变
- `src/components/mobile/Header.tsx` - 只需传递回调

### 4.4 需要修改的文件

**`src/utils/fs-storage.ts`**：
- 新增 `getAppDataDirectoryHandle()` - 获取 APP 沙箱目录
- 修改 `getLedgersIndexHandle()` - 改为使用沙箱目录而非 `ledgerDirHandle`

---

## 五、关键文件路径

| 文件 | 操作 | 说明 |
|------|------|------|
| `src/core/services/LedgerManager.ts` | 新增 | 决策层，约 300 行 |
| `src/core/services/LedgerService.ts` | 重构 | 移除索引管理，保留内容管理 |
| `src/views/MobileApp.tsx` | 修改 | 改为调用 LedgerManager |
| `src/utils/fs-storage.ts` | 不变 | 已有完整底层函数 |
| `src/components/mobile/LedgerSwitcher.tsx` | 不变 | UI 组件 |

---

## 六、验证步骤

### 6.1 首次启动（无索引文件）

1. 清除 `virtual_android_filesys/Documents_path/PixelBill/` 下所有文件
2. 刷新页面
3. 预期日志：
   ```
   [LedgerManager] Initializing...
   [LedgerManager] Syncing index with files...
   [LedgerManager] Created default ledger file
   [LedgerService] Loading from handle...
   ```
4. 点击 `[CHOOSE_LEDGER]` 应显示只有 `default` 的列表

### 6.2 手动导入账本文件（核心场景！）

1. 复制一个现有的 `.pixelbill.json` 文件到 `PixelBill/` 目录
2. 刷新页面 或 点击 `[CHOOSE_LEDGER]`
3. 预期：
   - 控制台显示 `[LedgerManager] Found new ledger file: xxx`
   - 账本列表中显示新导入的账本
   - 索引文件已更新

### 6.3 手动删除账本文件（核心场景！）

1. 手动删除 `xxx.pixelbill.json` 文件
2. 刷新页面 或 点击 `[CHOOSE_LEDGER]`
3. 预期：
   - 控制台显示 `[LedgerManager] Removed orphaned ledger records`
   - 账本列表中不再显示该账本
   - 索引文件已更新

### 6.4 创建新账本

1. 点击 `+` 添加账本
2. 输入名称如 "旅行基金"
3. 点击 Save
4. 预期：
   - 面板关闭
   - 控制台显示 `[LedgerManager] Created ledger: 旅行基金`
   - 虚拟目录中出现 `旅行基金.pixelbill.json` 和 `ledgers.json`

### 6.5 切换账本

1. 再次点击 `[CHOOSE_LEDGER]`
2. 点击 "旅行基金"
3. 预期：
   - 面板关闭
   - 控制台显示 `[LedgerManager] Switched to ledger: 旅行基金`
   - `[LedgerService] Restarting with ledger: 旅行基金`
   - `ledgers.json` 中 `activeLedger` 更新为 "旅行基金"

### 6.6 删除账本

1. 左划 "旅行基金" 账本
2. 确认删除
3. 预期：
   - 弹出二次确认
   - 确认后自动切换回 default
   - `旅行基金.pixelbill.json` 被删除
   - `ledgers.json` 中移除该账本记录

### 6.7 文件丢失恢复

1. 手动删除 `active` 账本文件（如 "旅行基金.pixelbill.json"）
2. 刷新页面
3. 预期：
   - 控制台显示警告 `[LedgerManager] Active ledger "旅行基金" not found, falling back to default`
   - 如果 default 也存在，直接加载
   - 如果 default 也丢失，创建新的 default
   - UI 正常显示

### 6.8 JSON 损坏恢复

1. 手动修改 `default.pixelbill.json` 内容为无效 JSON
2. 刷新页面
3. 预期：
   - 控制台显示警告 `[LedgerService] JSON parse failed, rebuilding ledger...`
   - 自动重建账本数据
   - UI 正常显示

---

## 七、边界情况处理

| 场景 | 处理方式 |
|------|----------|
| 首次启动无索引文件 | 创建索引，创建 default 账本 |
| 索引文件损坏 | 重建索引，扫描所有 `.pixelbill.json` |
| active 账本文件丢失 | fallback 到 default |
| default 账本文件丢失 | 创建新的 default 账本 |
| 用户手动导入账本文件 | 下次同步时添加到索引 |
| 用户手动删除账本文件 | 下次同步时从索引移除 |
| JSON 解析失败 | LedgerService 重建账本数据 |
| 账本名称重复 | 阻止创建，显示"名称已存在" |
| 账本名称包含非法字符 | 提交时验证，显示错误提示 |
| 尝试删除 default | 阻止操作，显示提示 |
| 删除当前激活账本 | 自动切换到 default |

---

## 八、风险与注意事项

1. **向后兼容**：现有用户的 `default.pixelbill.json` 不受影响
2. **循环依赖**：`LedgerManager` 持有 `LedgerService` 引用，但 `LedgerService` 不应反向依赖 `Manager`
3. **并发写入**：`ledgers.json` 和账本文件的写入需要原子性保证
4. **测试环境**：确保虚拟文件系统正确劫持 Capacitor API
5. **单例模式**：`LedgerManager` 应为单例，避免多个实例状态不一致

---

## 九、实施顺序

1. 创建 `src/core/services/LedgerManager.ts`，实现完整接口
2. 重构 `LedgerService`，移除索引管理代码
3. 修改 `MobileApp.tsx`，改为调用 `LedgerManager`
4. 测试验证（按第六部分步骤，重点测试 6.2 和 6.3）
5. 更新文档 `docs/ledger-switch-feature.md`
