
# 百鸽 (ygocdb.com) API 接口说明文档

> 游戏王卡片查询工具 · 开发者参考
>
> API 版本：v0（不稳定，字段可能随时变更）
>
> 基础 URL：`https://ygocdb.com/`
>
> Lua SDK 路径：`src/ygocdb/api/`

---

## 目录

1. [概述](#1-概述)
2. [通用说明](#2-通用说明)
3. [API 接口总览](#3-api-接口总览)
4. [单卡查询 — `card.lua`](#4-单卡查询--cardlua)
5. [全卡数据 — `cards.lua`](#5-全卡数据--cardslua)
6. [全卡 MD5 校验 — `cards.lua`](#6-全卡-md5-校验--cardslua)
7. [发售日期 — `release_dates.lua`](#7-发售日期--release_dateslua)
8. [禁限卡表 — `limits.lua`](#8-禁限卡表--limitslua)
9. [卡片搜索 — `search.lua`](#9-卡片搜索--searchlua)
10. [批量查询 — `cardset.lua`](#10-批量查询--cardsetlua)
11. [卡片 ID 变更记录 — `changelog.lua`](#11-卡片-id-变更记录--changeloglua)
12. [卡图 CDN — `image.lua`](#12-卡图-cdn--imagelua)
13. [附录：data 字段位运算说明](#13-附录data-字段位运算说明)

---

## 1. 概述

百鸽（ygocdb.com）是一个游戏王卡片查询工具，由开发者 Mercury233 维护。它提供了一组 RESTful 风格的 API 接口，方便开发者获取游戏王卡片的相关信息，包括单卡查询、全卡批量下载、卡片搜索、禁限卡表、发售日期等。

百鸽同时提供了中文（YGOPro 译名、官方简中译名、Master Duel 译名）、日文、英文名称及效果文本，是中文游戏王社区的重要数据源。

本仓库为每个 API 功能实现了独立的 **Lua 接口模块**，零第三方 Lua 依赖，优先使用 LuaSocket，回退到系统 `curl`。

---

## 2. 通用说明

### 基础 URL

```
https://ygocdb.com/
```

### 请求方法

| 方法   | 适用接口                                |
|--------|----------------------------------------|
| `GET`  | 除 `cardset` 外所有接口                  |
| `POST` | `/api/v0/cardset`（批量查询）            |

### CORS 支持

返回的 `Access-Control-Allow-Origin` 始终为 `*`，支持前端跨域调用。

### JSONP 支持

部分接口支持 `callback` 参数，指定后返回 JSONP 格式（回调函数包裹的 JSON）。

### 版本与稳定性

当前 API 版本为 v0，属于不稳定版本，字段可能随时变更或增加新功能。

### Lua SDK 依赖

- **优先**：LuaSocket + LuaSec（`socket`、`ssl.https`、`ltn12`）
- **回退**：系统 `curl` 命令（自动降级，无需额外安装 Lua 库）
- **JSON**：自带纯 Lua JSON 编解码（`json.lua`），无第三方依赖

### 快速开始

```lua
local ygocdb = require("ygocdb.api")

-- 单卡查询
local card, err = ygocdb.card.get(16178681)

-- 搜索卡片
local results, err = ygocdb.search.cards("青眼白龙")

-- 批量查询
local data, err = ygocdb.cardset.by_ids({89631139, 78872731})

-- 获取卡图 URL
local url = ygocdb.image.ygopro_thumb(16178681, "thumb")
```

---

## 3. API 接口总览

| 接口路径                         | 方法   | 功能说明                   | Lua 模块            |
|----------------------------------|--------|---------------------------|---------------------|
| `/api/v0/card/:cardId`           | GET    | 获取指定 ID 的单张卡片信息   | `card.lua`          |
| `/api/v0/cards.zip`              | GET    | 一次性获取所有卡片信息（ZIP）| `cards.lua`         |
| `/api/v0/cards.zip.md5`          | GET    | 获取全卡数据 ZIP 的 MD5     | `cards.lua`         |
| `/api/v0/releaseDates.json`      | GET    | 获取所有卡片的发售日期与卡包  | `release_dates.lua` |
| `/api/v0/limits.json`            | GET    | 获取当前禁限卡表，可选历史   | `limits.lua`        |
| `/api/v0/?search=:query`         | GET    | 按关键词搜索卡片            | `search.lua`        |
| `/api/v0/cardset`                | POST   | 批量获取多张卡片信息        | `cardset.lua`       |
| `/api/v0/idChangelog.jsonp`      | GET    | 卡片 ID 变更记录（JSON）    | `changelog.lua`     |
| `/api/v0/idChangelogArray.jsonp`  | GET    | 卡片 ID 变更记录（数组）    | `changelog.lua`     |
| `/api/v0/idChangelog.txt`        | GET    | 卡片 ID 变更记录（纯文本）   | `changelog.lua`     |
| `cdn.233.momobako.com`           | GET    | 卡图 CDN                   | `image.lua`         |

### 项目结构

```
src/ygocdb/api/
├── init.lua              # 模块入口，统一导出
├── http.lua              # HTTP 客户端（LuaSocket / curl 回退）
├── json.lua              # 纯 Lua JSON 编解码
├── card.lua              # 单卡查询
├── cards.lua             # 全卡数据 + MD5 校验
├── search.lua            # 卡片搜索
├── cardset.lua           # 批量查询
├── release_dates.lua     # 发售日期
├── limits.lua            # 禁限卡表
├── changelog.lua         # ID 变更记录
└── image.lua             # 卡图 CDN 辅助
```

---

## 4. 单卡查询 — `card.lua`

### API: `GET /api/v0/card/:cardId`

获取 ID（密码）为 `:cardId` 的卡片信息。

### 函数

#### `card.get(card_id, opts)`

| 参数       | 类型               | 必填 | 说明                           |
|------------|-------------------|------|-------------------------------|
| `card_id`  | `number` / `string` | 是   | 卡片密码，如 `16178681`        |
| `opts`     | `table`           | 否   | 可选参数（见下表）              |

| opts 字段   | 类型     | 说明                           |
|-------------|----------|-------------------------------|
| `show`      | `string` | 设为 `"all"` 时返回完整卡片信息  |
| `callback`  | `string` | 设置 JSONP 回调函数名           |

**返回值**: `card_info(table)`, `error(string|nil)`

#### `card.get_full(card_id)`

便捷方法，等价于 `card.get(card_id, { show = "all" })`。

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 基本查询
local info, err = ygocdb.card.get(16178681)
if info then
    print(info.text.name)       -- "异色眼灵摆龙"
    print(info.text.desc)       -- 效果文本
    print(info.data.atk)        -- 2500
end

-- 完整信息查询
local full, err = ygocdb.card.get_full(89631139)
```

### 返回结构

```json
{
  "id": 16178681,
  "cid": 11213,
  "data": {
    "ot": 11,
    "setcode": 284295321,
    "type": 16777249,
    "atk": 2500,
    "def": 2000,
    "level": 67371015,
    "race": 8192,
    "attribute": 32
  },
  "text": {
    "name": "异色眼灵摆龙",
    "sc_name": "异色眼灵摆龙",
    "md_name": "异色眼灵摆龙",
    "types": "[怪兽|效果|灵摆] 龙/暗\n[★7] 2500/2000  4/4",
    "desc": "【灵摆效果】…"
  }
}
```

### 字段说明

| 字段             | 层级   | 说明                                                |
|------------------|--------|-----------------------------------------------------|
| `id`             | 顶层   | 卡片左下角的密码                                     |
| `cid`            | 顶层   | 卡片的官方数据库唯一标识符                            |
| `data`           | 顶层   | 卡片基本信息，格式与 YGOPro 相同（位运算编码）        |
| `data.ot`        | data   | OT 字段（OCG/TCG 适用范围）                          |
| `data.setcode`   | data   | 所属系列代号（位运算编码）                            |
| `data.type`      | data   | 卡片类型（位运算编码）                                |
| `data.atk`       | data   | 攻击力（`-2` 表示 `?`，`-1` 表示不确定）              |
| `data.def`       | data   | 守备力（`-2` 表示 `?`，`-1` 表示不确定）              |
| `data.level`     | data   | 等级/阶级/灵摆刻度（复合编码）                        |
| `data.race`      | data   | 种族（位运算编码）                                    |
| `data.attribute` | data   | 属性（位运算编码）                                    |
| `text`           | 顶层   | 卡片的文本信息                                        |
| `text.name`      | text   | 卡片名称（YGOPro 中文译名）                           |
| `text.sc_name`   | text   | 官方简体中文名称，无译名时省略                         |
| `text.md_name`   | text   | Master Duel 中文名称，无译名时省略                    |
| `text.types`     | text   | 卡片类型标签与属性/星级/攻守的格式化文本               |
| `text.desc`      | text   | 卡片效果文本                                          |
| `text.pdesc`     | text   | 灵摆效果文本（非灵摆卡无此字段或为空）                 |

---

## 5. 全卡数据 — `cards.lua`

### API: `GET /api/v0/cards.zip`

一次性获取所有卡片信息，返回二进制 ZIP 压缩包，解压后得到 `cards.json` 文件。

### 函数

#### `cards.download_zip(file_path)`

下载全卡数据 ZIP 文件到本地。

| 参数        | 类型     | 说明                  |
|-------------|----------|----------------------|
| `file_path` | `string` | 保存路径，如 `"cards.zip"` |

**返回值**: `file_path(string)`, `error(string|nil)`

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 下载全卡 ZIP
local path, err = ygocdb.cards.download_zip("cards.zip")
if path then
    print("下载完成: " .. path)
end
```

### 返回结构

解压后的 `cards.json` 是一个 JSON 对象，以 `cid` 为键：

```json
{
  "4007": {
    "cid": 4007,
    "id": 89631139,
    "cn_name": "青眼白龙",
    "sc_name": "青眼白龙",
    "md_name": "青眼白龙",
    "nwbbs_n": "青眼白龙",
    "cnocg_n": "蓝眼白龙",
    "jp_ruby": "ブルーアイズ・ホワイト・ドラゴン",
    "jp_name": "青眼の白龍",
    "en_name": "Blue-Eyes White Dragon",
    "text": {
      "types": "[怪兽|通常] 龙/光\n[★8] 3000/2500",
      "pdesc": "",
      "desc": "以高攻击力著称的传说之龙。…"
    },
    "data": {
      "ot": 11, "setcode": 221, "type": 17,
      "atk": 3000, "def": 2500, "level": 8,
      "race": 8192, "attribute": 16
    }
  }
}
```

### 全卡数据字段说明

| 字段        | 说明                                       |
|-------------|-------------------------------------------|
| `cid`       | 卡片的官方数据库唯一标识符                  |
| `id`        | 卡片密码                                   |
| `cn_name`   | 中文名称（YGOPro 译名）                     |
| `sc_name`   | 官方简体中文名称                            |
| `md_name`   | Master Duel 中文名称                       |
| `nwbbs_n`   | NWBBS 论坛译名                             |
| `cnocg_n`   | CNOCG 论坛译名                             |
| `jp_ruby`   | 日文注音（ruby 文本）                       |
| `jp_name`   | 日文名称                                   |
| `en_name`   | 英文名称                                   |
| `wiki_en`   | Yugipedia 英文名称（正式发售的卡无此字段）   |
| `text.types`| 卡片类型标签与属性/星级/攻守                |
| `text.pdesc`| 灵摆效果文本                                |
| `text.desc` | 卡片效果文本                                |
| `data.*`    | 卡片基本信息（同单卡查询 data 字段）         |

---

## 6. 全卡 MD5 校验 — `cards.lua`

### API: `GET /api/v0/cards.zip.md5`

获取 `cards.zip` 中 `cards.json` 的 MD5 校验值。

### 函数

#### `cards.get_md5()`

获取远程全卡数据的 MD5 校验值。

**返回值**: `md5(string)`, `error(string|nil)`

#### `cards.check_update(local_md5)`

检查全卡数据是否有更新。

| 参数          | 类型     | 说明                |
|---------------|----------|---------------------|
| `local_md5`   | `string` | 本地保存的 MD5 值    |

**返回值**: `has_update(boolean)`, `remote_md5(string)`, `error(string|nil)`

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 获取远程 MD5
local md5, err = ygocdb.cards.get_md5()
print("远程 MD5: " .. md5)

-- 检查是否需要更新
local local_md5 = "a1b2c3d4..." -- 从本地缓存读取
local has_update, remote_md5 = ygocdb.cards.check_update(local_md5)
if has_update then
    print("数据有更新，正在下载…")
    ygocdb.cards.download_zip("cards.zip")
end
```

### 使用建议

如需在客户端自动化获取 `cards.zip`，请务必先校验 MD5 值，仅在有更新时重新下载，以减少服务器负载和带宽消耗。

---

## 7. 发售日期 — `release_dates.lua`

### API: `GET /api/v0/releaseDates.json`

获取所有卡片的 CID、ID 及日文、英文、简体中文版的首次发售日期和卡包名称。

### 函数

#### `release_dates.get_all()`

获取所有卡片的发售日期信息。

**返回值**: `dates(array)`, `error(string|nil)`

#### `release_dates.get_by_cid(cid)`

获取指定 cid 的卡片发售日期。

| 参数   | 类型     | 说明                         |
|--------|----------|------------------------------|
| `cid`  | `number` | 官方数据库唯一标识符          |

**返回值**: `release_info(table|nil)`, `error(string|nil)`

#### `release_dates.get_by_language(lang)`

获取指定语种的发售日期列表。

| 参数   | 类型     | 说明                        |
|--------|----------|------------------------------|
| `lang` | `string` | 语种代码：`"jp"` / `"en"` / `"sc"` |

**返回值**: `filtered(array)`, `error(string|nil)`

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 获取所有发售日期
local all, err = ygocdb.release_dates.get_all()

-- 按 cid 查询
local info, err = ygocdb.release_dates.get_by_cid(4007)
if info then
    print(info.release.jp.date)  -- "1999-03-06"
    print(info.release.sc.pack)  -- "主题卡组 「青眼龍轰临」"
end

-- 获取所有简体中文版发售记录
local sc_cards, err = ygocdb.release_dates.get_by_language("sc")
```

### 返回结构

```json
[
  {
    "cid": 4007,
    "id": 89631139,
    "release": {
      "jp": { "date": "1999-03-06", "pack": "STARTER BOX 劇場限定版" },
      "en": { "date": "2002-03-08", "pack": "LEGEND OF BLUE EYES WHITE DRAGON" },
      "sc": { "date": "2020-09-26", "pack": "主题卡组 「青眼龍轰临」" }
    }
  }
]
```

> 未发售时对应语种为 `null`；卡包存在但日期不详时仅 `date` 为 `null`。

---

## 8. 禁限卡表 — `limits.lua`

### API: `GET /api/v0/limits.json`

获取日文、英文、简体中文的当前禁限卡表。

### 函数

#### `limits.get(opts)`

| 参数   | 类型     | 必填 | 说明                                          |
|--------|----------|------|-----------------------------------------------|
| `opts` | `table`  | 否   | `{ show = "all" }` 时追加所有历史禁限卡表      |

**返回值**: `limits_table(table)`, `error(string|nil)`

#### `limits.current()`

获取当前禁限卡表（不含历史）。等价于 `limits.get()`。

#### `limits.history()`

获取所有禁限卡表（含历史）。等价于 `limits.get({ show = "all" })`。

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 当前禁限卡表
local current, err = ygocdb.limits.current()

-- 含历史卡表
local history, err = ygocdb.limits.history()
if history and history.old then
    -- history.old.jp["2024-04-01"] 等格式存储历史卡表
end
```

### 返回说明

返回 JSON 对象，按语种（`jp` / `en` / `sc`）包含当前禁限卡表。设为 `show=all` 时追加 `old` 字段，其中按语种和生效日期保存所有历史禁限卡。

---

## 9. 卡片搜索 — `search.lua`

### API: `GET /api/v0/?search=:query`

按关键词搜索卡片，支持卡片名称、效果文本、卡片密码和 cid。

### 函数

#### `search.cards(query, opts)`

| 参数     | 类型     | 必填 | 说明                            |
|----------|----------|------|--------------------------------|
| `query`  | `string` | 是   | 搜索关键词（名称、效果、密码、cid）|
| `opts`   | `table`  | 否   | 可选参数（见下表）               |

| opts 字段    | 类型     | 说明                          |
|--------------|----------|-------------------------------|
| `start`      | `number` | 返回结果起始位置，默认 `0`     |
| `callback`   | `string` | 设置 JSONP 回调函数名          |

**返回值**: `result_table(table)`, `error(string|nil)`

- `result_table.result` — 搜索结果数组
- `result_table.next` — 下一页起始位置（`0` 表示无更多结果）

#### `search.all(query)`

搜索所有匹配结果（自动分页）。

**返回值**: `results(array)`, `error(string|nil)` — 所有匹配卡片的数组

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 搜索第一页
local result, err = ygocdb.search.cards("青眼白龙")
if result then
    for _, card in ipairs(result.result) do
        print(card.cn_name, card.data.atk, "weight=" .. card.weight)
    end
    print("下一页起始: " .. result.next)
end

-- 分页请求
local page2, err = ygocdb.search.cards("青眼白龙", { start = 2 })

-- 获取所有匹配结果
local all, err = ygocdb.search.all("青眼白龙")
print("总匹配数: " .. #all)
```

### 返回结构

```json
{
  "result": [
    {
      "cid": 4007,
      "id": 89631139,
      "cn_name": "青眼白龙",
      "sc_name": "青眼白龙",
      "md_name": "青眼白龙",
      "nwbbs_n": "青眼白龙",
      "cnocg_n": "蓝眼白龙",
      "jp_ruby": "ブルーアイズ・ホワイト・ドラゴン",
      "jp_name": "青眼の白龍",
      "en_name": "Blue-Eyes White Dragon",
      "text": {
        "types": "[怪兽|通常] 龙/光\n[★8] 3000/2500",
        "pdesc": "",
        "desc": "以高攻击力著称的传说之龙。…"
      },
      "data": { "ot": 11, "setcode": 221, "type": 17, "atk": 3000, "def": 2500, "level": 8, "race": 8192, "attribute": 16 },
      "html": { "pdesc": "", "desc": "以高攻击力著称的传说之龙。…", "refer": {} },
      "weight": 100,
      "faqcount": 88,
      "artid": 0
    }
  ],
  "next": 2
}
```

### 搜索结果额外字段

| 字段           | 说明                                        |
|----------------|---------------------------------------------|
| `result`       | 搜索结果数组，每个元素为卡片对象              |
| `next`         | 下一页结果的起始位置，`0` 表示没有更多结果     |
| `weight`       | 匹配权重，`100` 表示完全匹配                   |
| `html`         | HTML 富文本版本的效果文本（含链接与 tooltip）   |
| `html.desc`    | 带卡名超链接的效果文本 HTML                    |
| `html.pdesc`   | 带卡名超链接的灵摆效果文本 HTML                |
| `html.refer`   | 当前卡片效果中引用的其他卡片 ID 映射           |
| `faqcount`     | 该卡片的 FAQ 数量                             |
| `artid`        | 卡图变体 ID（`0` 表示默认卡图）                |

---

## 10. 批量查询 — `cardset.lua`

### API: `POST /api/v0/cardset`

批量获取多张卡片信息。这是唯一支持 POST 方法的接口。请求体为 JSON 格式，可按密码、cid 或卡片名称查询。

### 函数

#### `cardset.query(opts)`

| 参数   | 类型     | 说明                                   |
|--------|----------|----------------------------------------|
| `opts` | `table`  | 查询参数（见下表），至少提供一个         |

| opts 字段 | 类型       | 说明                         |
|-----------|------------|------------------------------|
| `ids`     | `number[]` | 卡片密码数组                  |
| `cids`    | `number[]` | cid 数组                     |
| `names`   | `string[]` | 卡片名称字符串数组            |

**返回值**: `result(table)`, `error(string|nil)` — 以请求中的 id/cid/名称为键

#### `cardset.by_ids(ids)`

按密码批量查询。等价于 `cardset.query({ ids = ids })`。

#### `cardset.by_cids(cids)`

按 cid 批量查询。等价于 `cardset.query({ cids = cids })`。

#### `cardset.by_names(names)`

按卡名批量查询。等价于 `cardset.query({ names = names })`。

### 限制与注意事项

- 三类参数合计不能超过 **100 条**
- 为避免返回值中混淆，不建议同时使用 `ids`、`cids` 和 `names`
- 找不到对应卡片时，该键不会出现在返回结果中
- `names` 中每个名称按搜索逻辑返回权重最高的一张卡片

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 按密码批量查询
local data, err = ygocdb.cardset.by_ids({ 78872731, 89631139 })
if data then
    local card = data["89631139"]
    print(card.text.name)  -- "青眼白龙"
end

-- 按 cid 批量查询
local data, err = ygocdb.cardset.by_cids({ 4007, 4008 })

-- 按卡名批量查询
local data, err = ygocdb.cardset.by_names({ "青眼白龙", "黑魔导" })

-- 混合查询
local data, err = ygocdb.cardset.query({
    ids = { 89631139 },
    cids = { 4007 },
    names = { "青眼白龙" }
})
```

### 请求示例（HTTP 原始格式）

```http
POST https://ygocdb.com/api/v0/cardset
Content-Type: application/json

{
  "ids": [78872731, 89631139],
  "cids": [4007],
  "names": ["青眼白龙"]
}
```

### 返回示例

```json
{
  "78872731": { "id": 78872731, "cid": 12749, "data": { ... }, "text": { ... } },
  "89631139": { "id": 89631139, "cid": 4007, "data": { ... }, "text": { ... } },
  "4007":     { "id": 89631139, "cid": 4007, "data": { ... }, "text": { ... } },
  "青眼白龙":  { "id": 89631139, "cid": 4007, "data": { ... }, "text": { ... } }
}
```

---

## 11. 卡片 ID 变更记录 — `changelog.lua`

部分新发售的卡片会暂时使用 YGOPro 先行卡的 ID（9 位数字），在正式发售后修改为实际卡片密码。此处提供三种格式的变更记录。

### 函数

#### `changelog.get_json(opts)`

获取 ID 变更记录（JSON 格式）。

| 参数       | 类型     | 说明                     |
|------------|----------|--------------------------|
| `opts.callback` | `string` | 可选 JSONP 回调函数名 |

**返回值**: `mapping(table)`, `error(string|nil)` — 旧 ID -> 新 ID 的映射表

#### `changelog.get_array(opts)`

获取 ID 变更记录（数组格式）。

**返回值**: `array_data(table)`, `error(string|nil)` — 包含两个等长数组

#### `changelog.get_text()`

获取 ID 变更记录（纯文本格式）。

**返回值**: `text(string)`, `error(string|nil)` — 每行一条记录

#### `changelog.lookup(old_id)`

查询指定旧 ID 对应的新 ID。

| 参数      | 类型               | 说明           |
|-----------|-------------------|----------------|
| `old_id`  | `number` / `string` | 旧 ID          |

**返回值**: `new_id(number|nil)`, `error(string|nil)`

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 获取完整映射表
local mapping, err = ygocdb.changelog.get_json()
if mapping then
    for old_id, new_id in pairs(mapping) do
        print(old_id .. " -> " .. new_id)
    end
end

-- 查询单个 ID
local new_id, err = ygocdb.changelog.lookup(100000001)
if new_id then
    print("新 ID: " .. new_id)
end

-- 获取纯文本格式
local text, err = ygocdb.changelog.get_text()
print(text)
```

---

## 12. 卡图 CDN — `image.lua`

非 API 接口，用于构建卡图 URL。CDN 地址：`cdn.233.momobako.com`

> 服务器是自费的，请合理使用。大流量或商业项目请自行建立缓存或镜像，不保证服务稳定性。

### 函数

#### `image.url(card_id, source, size)`

构建卡图 URL。

| 参数       | 类型     | 默认            | 说明                                       |
|------------|----------|-----------------|--------------------------------------------|
| `card_id`  | `number`/`string` | —       | 卡片密码                                    |
| `source`   | `string` | `"ygopro_pics"` | 卡图来源（见下表）                           |
| `size`     | `string` | `nil`（原图）    | 缩略图尺寸（见下表）                         |

**卡图来源 (`source`)**

| source          | 格式   | 路径                      | 说明           |
|-----------------|--------|---------------------------|----------------|
| `"ygopro_pics"` | JPEG   | `/ygopro/pics/{id}.jpg`   | YGOPro 卡图原图 |
| `"jp"`          | WebP   | `/ygoimg/jp/{id}.webp`    | 日文版卡图     |
| `"en"`          | WebP   | `/ygoimg/en/{id}.webp`    | 英文版卡图     |
| `"sc"`          | WebP   | `/ygoimg/sc/{id}.webp`    | 简体中文版卡图 |
| `"ygopro"`      | WebP   | `/ygoimg/ygopro/{id}.webp` | YGOPro 版卡图  |

**缩略图尺寸 (`size`)**

| size      | 尺寸      | 说明                                |
|-----------|-----------|-------------------------------------|
| `"half"`  | 200×290   | 缩略图（中等）                       |
| `"thumb2"`| 82×120    | 缩略图（小）                         |
| `"thumb"` | 44×64     | 缩略图（超小）                       |
| `"art"`   | 256×256   | 中间图（仅限 `/ygopro/pics`）         |
| `"artp"`  | 290×216   | 灵摆卡中间图（仅限 `/ygopro/pics`）   |

#### 便捷函数

| 函数                        | 说明                                |
|-----------------------------|-------------------------------------|
| `image.ygopro_full(id)`     | YGOPro 卡图原图 URL                  |
| `image.ygopro_thumb(id, sz)`| YGOPro 卡图缩略图 URL                |
| `image.jp(id, sz)`          | 日文版卡图 URL                       |
| `image.en(id, sz)`          | 英文版卡图 URL                       |
| `image.sc(id, sz)`          | 简体中文版卡图 URL                   |
| `image.metadata_url(src)`   | 指定目录的 metadata 文件 URL         |

### 示例

```lua
local ygocdb = require("ygocdb.api")

-- 构建卡图 URL
local url = ygocdb.image.url(16178681, "ygopro_pics", "thumb")
-- https://cdn.233.momobako.com/ygopro/pics/16178681.jpg!thumb

local url = ygocdb.image.jp(16178681)
-- https://cdn.233.momobako.com/ygoimg/jp/16178681.webp

local url = ygocdb.image.sc(16178681, "half")
-- https://cdn.233.momobako.com/ygoimg/sc/16178681.webp!half

-- 获取 metadata URL
local meta_url = ygocdb.image.metadata_url("sc")
-- https://cdn.233.momobako.com/ygoimg/sc/metadata
```

### Metadata

`ygoimg` 下每个目录都包含一个 `metadata` 文件，记录该目录下所有图片的元数据（文件名、大小、修改时间、MD5 值）。建立镜像时请参考该文件判断是否需要更新。

```
16178681.webp:155282,1766990124,c0db487a5a36ece9d7ca4b0248bab32a
```

---

## 13. 附录：data 字段位运算说明

`data` 对象中的多个字段使用位运算编码，与 YGOPro 卡片数据库格式完全一致。详细解析请参考 [YGOPro Wiki](https://github.com/Fluorohydride/ygopro/wiki/卡片数据库)。

### attribute（属性）

| 值     | 属性          |
|--------|---------------|
| `0x01` | 地 (EARTH)    |
| `0x02` | 水 (WATER)    |
| `0x04` | 炎 (FIRE)     |
| `0x08` | 风 (WIND)     |
| `0x10` | 光 (LIGHT)    |
| `0x20` | 暗 (DARK)     |
| `0x40` | 神 (DIVINE)   |

### level（等级/阶级/刻度）

`level` 字段为复合编码：

- 低 8 位为等级/阶级，`0xff` 表示 XYZ 阶级
- 高位用于灵摆刻度（左刻度 `<< 16` | 右刻度 `<< 24`）
- 非灵摆卡高位为 `0`

```lua
-- 解析 level 字段
local function parse_level(level)
    local rank = (level & 0xff) == 0xff
    local star = level & 0xff
    local left_scale = (level >> 16) & 0xff
    local right_scale = (level >> 24) & 0xff
    local is_pendulum = left_scale ~= 0 or right_scale ~= 0
    return {
        star = star,
        rank = rank,
        left_scale = left_scale,
        right_scale = right_scale,
        is_pendulum = is_pendulum,
    }
end
```

### race（种族）

种族使用位掩码，每位对应一个种族，可多种族同时设置。常见值：

| 值       | 种族   |
|----------|--------|
| `0x800`  | 龙族   |
| `0x2000` | 战士族 |
| `0x1000` | 魔法师 |
| `0x40`   | 天使族 |
| `0x10`   | 恶魔族 |

### type（卡片类型）

卡片类型同样使用位掩码：

| 值          | 类型   |
|-------------|--------|
| `0x1`       | 怪兽   |
| `0x2`       | 魔法   |
| `0x4`       | 陷阱   |
| `0x10`      | 通常   |
| `0x20`      | 效果   |
| `0x1000000` | 灵摆   |

### setcode（系列代号）

系列代号使用位运算编码，每 16 位表示一个系列归属，最多可归属 4 个系列，按低位到高位排列。

### 参考链接

- [YGOPro 卡片数据库 Wiki](https://github.com/Fluorohydride/ygopro/wiki/卡片数据库)

---

> 本文档基于 ygocdb.com 公开 API 页面整理生成，仅供参考。
>
> API 维护者：Mercury233 | 网站：https://ygocdb.com/