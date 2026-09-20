# numerounius

游戏王卡片查询工具 [百鸽](https://ygocdb.com/) 的 Lua SDK 及 RAG 检索推理系统。

## 项目组成

### 一、API SDK（`src/ygocdb/api/`）

零第三方 Lua 依赖的百鸽 API 客户端，优先使用 LuaSocket，回退到系统 `curl`。

```lua
local ygocdb = require("ygocdb.api")

-- 单卡查询
local card, err = ygocdb.card.get(16178681)

-- 搜索卡片
local results, err = ygocdb.search.cards("青眼白龙")

-- 批量查询
local data, err = ygocdb.cardset.by_ids({ 89631139, 78872731 })

-- 获取卡图 URL
local url = ygocdb.image.ygopro_thumb(16178681, "thumb")
```

| 模块 | API 接口 | 功能 |
|------|---------|------|
| `card` | `GET /api/v0/card/:cardId` | 单卡查询 |
| `cards` | `GET /api/v0/cards.zip` | 全卡数据 + MD5 校验 |
| `search` | `GET /api/v0/?search=:query` | 卡片搜索 |
| `cardset` | `POST /api/v0/cardset` | 批量查询 |
| `release_dates` | `GET /api/v0/releaseDates.json` | 发售日期 |
| `limits` | `GET /api/v0/limits.json` | 禁限卡表 |
| `changelog` | `GET /api/v0/idChangelog.*` | ID 变更记录 |
| `image` | `cdn.233.momobako.com` | 卡图 CDN |

详细 API 文档见 [docs/ygocdb-api.md](docs/ygocdb-api.md)。

### 二、RAG 检索推理系统（`src/ygocdb/rag/`）

基于全卡数据（14,295 张），构建卡片效果 RAG 系统，支持自然语言检索和规则推理。

```lua
local retriever = require("ygocdb.rag.retriever")
local reasoner = require("ygocdb.rag.reasoner")

retriever.init({
    cards_path        = "data/cards_clauses.json",
    name_index_path   = "data/name_index.json",
    bm25_path         = "data/bm25_index.json",
    graph_path        = "data/card_graph.json",
    vector_path       = "data/cards_vectors.bin",
    vector_index_path = "data/vector_index.json",
    embed_server      = "http://127.0.0.1:8788",
})

-- 混合检索（BM25 + 向量 + 图谱）
local results, query_type = retriever.search("灰流丽能不能无效融合召唤", { top_k = 5 })

-- LLM 推理（多厂商适配）
reasoner.init({ provider = "kimi-code" })
local answer = reasoner.ask("灰流丽能不能无效融合召唤？", results, query_type)
```

**8 步实施流程：**

| 步骤 | 模块 | 产出 | 说明 |
|------|------|------|------|
| 1 位运算解码 | `decoder.lua` | `cards_decoded.json` | type/attribute/level/race/setcode 位掩码解码 |
| 2 效果拆分 | `clause_splitter.lua` | `cards_clauses.json` | ①②③ 子句拆分 + 效果类型标注 |
| 3 卡名图谱 | `graph_builder.lua` | `card_graph.json` + `name_index.json` | 「卡名」引用邻接表 + 倒排表 |
| 4 向量生成 | `run_step4_vectors.py` | `cards_vectors.bin` | BGE-M3 1024 维，GPU 加速 |
| 5 BM25 索引 | `bm25_search.lua` | `bm25_index.json` | 词表匹配 + 2-gram 分词 + 卡名加权 |
| 6 混合检索 | `retriever.lua` | — | 向量 + BM25 + 图谱融合 + 子句精排 |
| 7 Prompt 组装 | `prompt_builder.lua` | `rules.json` | 三种模板 + 规则知识库 |
| 8 LLM 推理 | `reasoner.lua` | — | 多厂商适配 + 自验证 |

**LLM 厂商适配（`config/llm_providers.json`）：**

| 厂商 | 模型 | 密钥来源 |
|------|------|---------|
| Kimi Code (Desktop) | k2d8-preview | 本地 key 文件自动读取 |
| DeepSeek | deepseek-chat | 环境变量 DEEPSEEK_API_KEY |
| 智谱 GLM | glm-4-flash | 环境变量 ZHIPU_API_KEY |
| 硅基流动 | DeepSeek-V3 | 环境变量 SILICONFLOW_API_KEY |
| OpenAI | gpt-4o-mini | 环境变量 OPENAI_API_KEY |
| Moonshot Kimi | moonshot-v1-8k | 环境变量 MOONSHOT_API_KEY |
| 通义千问 | qwen-plus | 环境变量 QWEN_API_KEY |

设计文档见 [docs/rag-system-design.md](docs/rag-system-design.md)，更新策略见 [docs/rag-update-strategy.md](docs/rag-update-strategy.md)。

## 目录结构

```
numerounius/
├── src/ygocdb/
│   ├── api/              # API SDK 模块
│   │   ├── http.lua      # HTTP 客户端（LuaSocket / curl 回退）
│   │   ├── json.lua      # 纯 Lua JSON 编解码
│   │   ├── card.lua      # 单卡查询
│   │   ├── cards.lua     # 全卡数据
│   │   ├── search.lua    # 卡片搜索
│   │   └── ...
│   └── rag/              # RAG 检索推理模块
│       ├── decoder.lua       # 步骤 1：位运算解码
│       ├── clause_splitter.lua # 步骤 2：效果拆分
│       ├── graph_builder.lua # 步骤 3：卡名图谱
│       ├── vector_search.lua # 步骤 6：向量检索
│       ├── bm25_search.lua   # 步骤 5：BM25 索引
│       ├── graph_search.lua  # 步骤 6：图谱扩展
│       ├── retriever.lua     # 步骤 6：混合检索引擎
│       ├── prompt_builder.lua # 步骤 7：Prompt 组装
│       ├── reasoner.lua      # 步骤 8：LLM 推理
│       └── init.lua          # 模块入口
├── scripts/              # 执行脚本
│   ├── run_step1_decode.lua ~ run_step8_reasoner.lua
│   ├── run_step4_vectors.py  # 向量生成（Python）
│   ├── embed_query.py        # 查询向量生成
│   ├── embed_server.py       # 查询向量常驻服务
│   └── demo_usage.lua        # 使用演示
├── config/
│   └── llm_providers.json # LLM 厂商配置
├── data/                  # 数据文件（.gitignore）
├── docs/                  # 文档
│   ├── ygocdb-api.md
│   ├── rag-system-design.md
│   └── rag-update-strategy.md
├── test/
│   ├── test_env_check.lua
│   └── test_ygocdb_api.lua
├── PROJECT.md             # 技术演进路线
└── requirements.txt       # Python 依赖
```

## 快速开始

```powershell
# 1. 下载全卡数据
lua -e "require('ygocdb.api.cards').download()"

# 2. 构建 RAG 索引（步骤 1-5）
lua scripts/run_step1_decode.lua
lua scripts/run_step2_split.lua
lua scripts/run_step3_graph.lua
D:\env\anaconda3\python.exe scripts\run_step4_vectors.py
lua scripts/run_step5_bm25.lua

# 3. 启动查询向量服务（可选，加速查询）
D:\env\anaconda3\python.exe scripts\embed_server.py --port 8788

# 4. 检索 + 问答
lua scripts/run_step8_reasoner.lua kimi-code .temp\q1.txt
```

## 环境要求

| 组件 | 版本 | 说明 |
|------|------|------|
| Lua | ≥ 5.3 | 原生位运算支持 |
| Python | ≥ 3.10 | 向量生成（BGE-M3） |
| torch | ≥ 2.5 | GPU 可选（CPU 也可用，慢约 20 倍） |
| curl | 任意 | HTTP 回退（无 LuaSocket 时） |
