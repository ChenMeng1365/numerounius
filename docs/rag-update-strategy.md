# 数据增量更新方案

---

## 核心结论

8 个步骤中，**步骤 1/2/3/5 全量重建加起来不到 10 秒**，直接重跑即可。唯一需要增量处理的是**步骤 4（向量生成）**，因为 BGE-M3 推理是全流程最耗时的环节（CPU 10-30 分钟）。

因此更新策略是：

```
检测更新 → 下载新数据 → diff 出变更卡 → 步骤1/2/3/5 全量重跑 → 步骤4 只算变更卡 → 重载索引
```

---

## 一、更新检测

### 检测机制

项目已有 MD5 校验链路，直接复用：

```
本地 cards.zip.md5  ↔  远程 /api/v0/cards.zip.md5
```

```lua
local ygocdb = require("ygocdb.api")

local local_md5 = read_file("data/cards.zip.md5")  -- 本地存的
local has_update, remote_md5 = ygocdb.cards.check_update(local_md5)

if has_update then
    -- 有更新，执行更新流程
end
```

### 检测频率

- 手动触发（推荐）：需要时跑一次更新脚本
- 定时检查（可选）：每天/每周检查一次 MD5，有更新则自动执行

---

## 二、变更识别（Diff）

### 主键选择

| 候选 | 覆盖率 | 唯一性 | 稳定性 | 选择 |
|------|--------|--------|--------|------|
| `cid` | 100% | 无重复 | 官方数据库唯一标识，最稳定 | **主键** |
| `id` | 99% | 无重复 | 先行卡正式发售后会改 ID（3,008 条变更记录） | 辅助 |
| `cn_name` | 99% | 有重复 | 译名可能变化 | 不用 |

用 `cid` 做 diff 主键，因为：
1. 100% 覆盖，包括 44 张无 id 的非正式卡
2. 无重复，每张卡唯一
3. 不会变（id 会变，cid 不会）

### Diff 流程

```
旧 cards.json  +  新 cards.json
        │
        ▼
按 cid 对比，分三类：
  · 新增卡片（新 json 有，旧 json 无）
  · 修改卡片（两边都有，但任意字段值不同）
  · 删除卡片（旧 json 有，新 json 无）
```

### 什么算"修改"

逐字段比较，任何一个字段变化就算修改：

```lua
local function is_modified(old_card, new_card)
    -- 逐层比较所有字段
    for _, key in ipairs({"id", "cn_name", "sc_name", "md_name", "nwbbs_n",
                          "cnocg_n", "jp_ruby", "jp_name", "en_name", "wiki_en"}) do
        if old_card[key] ~= new_card[key] then return true end
    end
    -- text 子字段
    for _, key in ipairs({"types", "pdesc", "desc"}) do
        if old_card.text[key] ~= new_card.text[key] then return true end
    end
    -- data 子字段
    for _, key in ipairs({"ot", "setcode", "type", "atk", "def",
                          "level", "race", "attribute"}) do
        if old_card.data[key] ~= new_card.data[key] then return true end
    end
    return false
end
```

### Diff 产出

```json
{
  "added": [11135, 11136, 11137],        // 新增卡的 cid 列表
  "modified": [4007, 11213, 9876],       // 修改卡的 cid 列表
  "removed": [9123],                      // 删除卡的 cid 列表
  "unchanged_count": 14200,               // 未变化的卡数
  "old_total": 14295,
  "new_total": 14302
}
```

---

## 三、各步骤的更新策略

### 总览

| 步骤 | 更新策略 | 耗时 | 理由 |
|------|---------|------|------|
| 步骤 1 位运算解码 | **全量重跑** | < 1 秒 | 纯计算，14K 条瞬间完成 |
| 步骤 2 子句拆分 | **全量重跑** | < 1 秒 | 纯计算，14K 条瞬间完成 |
| 步骤 3 引用图谱 | **全量重跑** | < 2 秒 | 图谱是全局结构，局部改不靠谱 |
| 步骤 4 向量生成 | **增量更新** | 仅处理变更卡 | BGE-M3 推理是瓶颈，只算新增+修改的卡 |
| 步骤 5 BM25 索引 | **全量重跑** | < 5 秒 | 倒排索引统计全局，局部改不如重建 |
| 步骤 6-8 运行时 | **重载索引** | < 1 秒 | 重新读取索引文件即可 |

### 步骤 1/2/3/5：全量重跑

这四步都是纯 Lua 计算，14,295 条数据全量处理不到 10 秒。增量更新逻辑反而比全量重建复杂得多（要处理局部增删改的一致性），得不偿失。

直接用新 `cards.json` 全量重跑，覆盖旧文件：

```
新 cards.json
  → decoder.lua        → cards_decoded.json（覆盖）
  → clause_splitter.lua → cards_clauses.json（覆盖）
  → graph_builder.lua   → card_graph.json + name_index.json（覆盖）
  → bm25_search.lua     → bm25_index.json（覆盖）
```

### 步骤 4：向量增量更新

这是唯一需要增量处理的步骤。

#### 增量策略

```
加载旧的 cards_vectors.bin + vector_index.json
  │
  ├─ 新增卡：生成新向量，追加到向量矩阵末尾
  │
  ├─ 修改卡：重新生成向量，原地替换旧行
  │
  ├─ 删除卡：标记为废弃（不从文件物理删除，避免重排）
  │          检索时跳过已废弃的行号
  │
  └─ 未变化卡：直接复用旧向量，不重新计算
```

#### 为什么删除卡不物理删除

向量矩阵是连续二进制布局，中间删一行会导致后面所有行号偏移。标记废弃 + 检索时跳过的成本远低于重排：

```json
// vector_index.json 新增 deprecated 字段
{
  "94415058": {"row": 0, "status": "active"},
  "91230001": {"row": 47, "status": "deprecated"}  // 已删除，检索时跳过
}
```

#### 增量更新的成本

| 场景 | 需重新计算的卡数 | 耗时（CPU） |
|------|----------------|-----------|
| 发售新包（+50 张新卡） | 50 | ~30 秒 |
| 效果文本修改（5 张改） | 5 | ~3 秒 |
| ID 变更（先行卡转正） | ~10 | ~6 秒 |
| 大版本更新（+200 改 50） | 250 | ~2 分钟 |

对比全量重建的 10-30 分钟，增量更新快了一个数量级。

#### 实现脚本

```
.temp/update_vectors.py

输入：
  - data/cards_clauses.json（新的）
  - data/cards_vectors.bin（旧的）
  - data/vector_index.json（旧的）
  - diff 结果（added/modified/removed）

输出：
  - data/cards_vectors.bin（更新的）
  - data/vector_index.json（更新的）
```

```python
# 伪代码
old_vectors = load_bin("data/cards_vectors.bin")
old_index = load_json("data/vector_index.json")

for cid in diff["added"] + diff["modified"]:
    text = build_text(cards_new[cid])
    vec = bge_m3.encode(text)
    if cid in old_index and old_index[cid]["status"] == "active":
        row = old_index[cid]["row"]       # 修改卡：原地替换
        old_vectors[row] = vec
    else:
        row = len(old_vectors)             # 新增卡：追加末尾
        old_vectors.append(vec)
        old_index[cid] = {"row": row, "status": "active"}

for cid in diff["removed"]:
    old_index[cid]["status"] = "deprecated"  # 删除卡：标记废弃

save_bin("data/cards_vectors.bin", old_vectors)
save_json("data/vector_index.json", old_index)
```

### 步骤 6-8：运行时重载

检索引擎和推理层不需要改动代码，只需重新加载索引文件：

```lua
-- 更新完成后，通知检索引擎重新加载
retriever.reload()  -- 重新读取所有索引文件
```

如果是常驻服务（FastAPI / Sinatra），提供手动重载接口或重启服务。

---

## 四、ID 变更的特殊处理

### 问题

先行卡使用临时 ID（9 位数字），正式发售后改为实际密码。`idChangelog.txt` 记录了 3,008 条这种变更：

```
100200002 23923758     // 旧 ID 100200002 → 新 ID 23923758
100200201 69133798
```

### 影响

- `cid` 不变 → diff 仍以 cid 为准，不受影响
- `id` 变了 → 在 diff 中体现为"修改卡"（id 字段不同）
- 名字倒排表（name_index.json）→ 全量重跑步骤 3 时自动更新
- 向量 → 如果效果文本没变，向量不需要重新生成；如果效果文本也变了，增量更新会自动处理

### 处理方式

不需要特殊处理。diff 以 `cid` 为主键，id 变更会被识别为"修改卡"，后续按正常增量流程处理。

---

## 五、完整更新流程

### 更新脚本

```
src/ygocdb/rag/update.lua  （或 update.py，步骤 4 部分）

执行顺序：
  1. 检查远程 MD5 vs 本地 MD5
  2. 如有更新：下载新 cards.zip → 解压 → 新 cards.json
  3. Diff 新旧 cards.json（以 cid 为主键）→ 产出 diff.json
  4. 全量重跑步骤 1/2/3/5（Lua，< 10 秒）
  5. 增量更新步骤 4（Python，仅处理变更卡）
  6. 备份旧 cards.json → cards.json.bak
  7. 更新本地 MD5 记录
  8. 通知运行时重载索引
```

### 执行命令

```bash
# 一键更新
lua src/ygocdb/rag/update.lua

# 或分步执行
lua src/ygocdb/rag/update.lua --check     # 仅检查是否有更新
lua src/ygocdb/rag/update.lua --download   # 下载新数据
lua src/ygocdb/rag/update.lua --rebuild    # 全量重建索引（步骤1/2/3/5）
lua src/ygocdb/rag/update.lua --vectors    # 增量更新向量（步骤4，调 Python）
```

### 更新前后的数据一致性

| 检查项 | 方法 |
|--------|------|
| 向量矩阵行数 = 索引条目数 | `len(vectors) == len(vector_index)` |
| 无 active 状态的行指向 deprecated 卡 | 遍历检查 |
| BM25 索引的 total_docs = cards_decoded 条目数 | 比对计数 |
| 图谱中无指向已删除卡的边 | 遍历 mentions 检查 cid 存在性 |

---

## 六、回滚机制

如果更新后发现问题，可以回滚：

```
备份文件（每次更新前自动创建）：
  data/cards.json.bak          → 旧版全卡数据
  data/cards_vectors.bin.bak   → 旧版向量矩阵
  data/vector_index.json.bak   → 旧版向量索引

回滚操作：
  将 .bak 文件还原为正式文件
  重新全量重跑步骤 1/2/3/5（< 10 秒）
  重载索引
```

---

## 七、更新频率建议

| 场景 | 频率 | 说明 |
|------|------|------|
| 日常 | 手动触发 | 需要时跑一次 `update.lua --check` |
| 新包发售 | 发售后 1-2 天 | 百鸽数据更新有滞后 |
| 规则大改 | 手动 | 如禁限卡表更新，重跑步骤 5 即可 |
| 定时检查 | 每周一次 | 可配 cron 定时任务自动检查 MD5 |

禁限卡表（`limits.json`）和发售日期（`releaseDates.json`）独立于 `cards.json`，如有需要可单独下载更新，不影响主流程。
