
# C1000

## 百鸽 (ygocdb.com) API Lua SDK

本仓库包含游戏王卡片查询工具 [百鸽](https://ygocdb.com/) 的 API 接口说明文档及 Lua SDK 实现。

### 快速开始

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

### 模块说明

| 模块             | API 接口                          | 功能               |
|------------------|-----------------------------------|--------------------|
| `card`           | `GET /api/v0/card/:cardId`        | 单卡查询            |
| `cards`          | `GET /api/v0/cards.zip`           | 全卡数据 + MD5 校验  |
| `search`         | `GET /api/v0/?search=:query`      | 卡片搜索            |
| `cardset`        | `POST /api/v0/cardset`            | 批量查询            |
| `release_dates`  | `GET /api/v0/releaseDates.json`   | 发售日期            |
| `limits`         | `GET /api/v0/limits.json`         | 禁限卡表            |
| `changelog`      | `GET /api/v0/idChangelog.*`       | ID 变更记录          |
| `image`          | `cdn.233.momobako.com`            | 卡图 CDN 辅助       |

详细文档见 [ygocdb-api.md](ygocdb-api.md)。