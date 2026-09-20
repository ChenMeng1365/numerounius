--[[
    bm25_search.lua - 步骤 5：BM25 关键词索引与检索

    分词策略:
        1. 词表精确匹配（游戏王核心术语，如 特殊召唤/破坏/除外）
        2. 未匹配的中文连续串按 2-gram 切分（保证卡名/短语可检索）
        3. 英文/数字按原样保留

    API:
        bm25_search.build(cards) -> index
        bm25_search.search(index, query_terms, opts) -> results[]
        bm25_search.tokenize(text) -> terms[]
        bm25_search.load(json_data) -> index
--]]

local bm25_search = {}

-- ==================== 游戏王术语词表 ====================

local VOCAB = {
    "特殊召唤", "破坏", "除外", "无效", "送去墓地", "抽卡",
    "检索", "解放", "融合", "同调", "超量", "连接", "灵摆",
    "仪式", "盖放", "表侧表示", "里侧表示", "战斗", "直接攻击",
    "表示形式", "控制权", "手卡", "卡组", "额外卡组", "墓地",
    "场上", "连锁", "时点", "诱发", "即时诱发", "起动效果",
    "永续效果", "翻转效果", "效果怪兽", "通常怪兽", "调整",
    "调整怪兽", "非调整", "素材", "对象", "发动", "适用",
    "魔法卡", "陷阱卡", "装备", "场地", "永续", "速攻",
    "反击", "攻击力", "守备力", "等级", "阶级", "刻度",
    "种族", "属性", "系列", "同名卡", "卡名", "文本",
    "伤害步骤", "伤害计算", "战斗阶段", "主要阶段", "结束阶段",
    "准备阶段", "抽卡阶段", "战阶", "主要阶段1", "主要阶段2",
    "咒文速度", "优先权", "错过时点", "规则", "支付",
    "代价", "效果处理", "效果适用", "效果无效化", "破坏并除外",
    "对手", "自己", "双方", "这张卡", "那只", "对方", "我方",
    "生命值", "基本分", "战斗伤害", "效果伤害", "代币", "衍生物",
    "除外区域", "灵摆区域", "魔法与陷阱区域", "怪兽区域",
    "上级召唤", "反转召唤", "特殊召唤成功", "召唤成功", "反转",
    "翻面", "变成", "视为", "当作", "计算", "不超过", "不低于",
    "丢弃", "从手卡", "从卡组", "从墓地", "从场上", "从额外卡组",
    "选择", "挑选", "可以", "场合", "才能发动", "才能",
    "然后", "那些", "那只怪兽", "那只魔法", "那只陷阱",
    "每回合", "1回合", "不能被", "不会", "无法", "必须",
}

-- ==================== 字符拆分 ====================
-- 将文本拆成元素列表：ASCII 单词 / 单个中文（多字节 UTF-8）

local function split_chars(text)
    local items = {}
    local pos = 1
    local len = #text

    while pos <= len do
        local b = text:byte(pos)
        if not b then break end

        if b < 128 then
            -- ASCII：收集连续字母数字下划线
            local start = pos
            while pos <= len do
                local bb = text:byte(pos)
                if bb and ((bb >= 48 and bb <= 57) or (bb >= 65 and bb <= 90)
                        or (bb >= 97 and bb <= 122) or bb == 95) then
                    pos = pos + 1
                else
                    break
                end
            end
            if pos > start then
                items[#items + 1] = text:sub(start, pos - 1)
            end
            -- 跳过 ASCII 标点/空白
            while pos <= len do
                local bb = text:byte(pos)
                if bb and bb < 128 and not ((bb >= 48 and bb <= 57) or (bb >= 65 and bb <= 90)
                        or (bb >= 97 and bb <= 122) or bb == 95) then
                    pos = pos + 1
                else
                    break
                end
            end
        else
            -- UTF-8 多字节字符（中文）
            local char_len
            if b >= 0xf0 then char_len = 4
            elseif b >= 0xe0 then char_len = 3
            elseif b >= 0xc0 then char_len = 2
            else char_len = 1 end
            local ch = text:sub(pos, pos + char_len - 1)
            items[#items + 1] = ch
            pos = pos + char_len
        end
    end

    return items
end

-- 中文标点集合（用于 is_chinese_str 判定）
-- 注意：不能用 pattern 字符类检测标点，Lua pattern 按字节匹配，
-- 会把大量正常汉字误判为标点（如"合"含字节 0x88 与"（"的字节冲突）
local PUNCT = { "，", "。", "：", "；", "！", "？", "、", "（", "）", "《", "》",
    "「", "」", "『", "』", "“", "”", "…", "·", "\229\133\128" } -- 最后一个为全角空格 U+3000
local PUNCT_SET = {}
for _, p in ipairs(PUNCT) do PUNCT_SET[p] = true end

-- 判断字符串是否全部为中文字符（非 ASCII 且不含中文标点）
local function is_chinese_str(s)
    if not s or s == "" then return false end
    for i = 1, #s do
        local b = s:byte(i)
        if b and b < 128 then return false end
    end
    if PUNCT_SET[s] then return false end
    return true
end

-- ==================== 分词（词表 + 2-gram）====================

local function tokenize(text)
    if not text then return {} end
    local items = split_chars(text)
    local tokens = {}
    local n = #items
    local i = 1

    while i <= n do
        local item = items[i]
        local matched = false

        -- 尝试词表匹配：从当前位置拼接 items 匹配 VOCAB
        if is_chinese_str(item) then
            for _, word in ipairs(VOCAB) do
                local wlen = #word
                local concat = item
                local j = i
                while #concat < wlen and j < n do
                    j = j + 1
                    concat = concat .. items[j]
                end
                if concat == word then
                    tokens[#tokens + 1] = word
                    i = j + 1
                    matched = true
                    break
                end
            end
        end

        if not matched then
            if item:match("^[%w_]+$") then
                -- ASCII 词（英文/数字）：原样保留
                tokens[#tokens + 1] = item
                i = i + 1
            elseif is_chinese_str(item) then
                -- 中文：收集连续中文段，做 2-gram
                local buf = { item }
                local j = i + 1
                while j <= n and is_chinese_str(items[j]) do
                    buf[#buf + 1] = items[j]
                    j = j + 1
                end
                local chinese_str = table.concat(buf)
                local c_items = split_chars(chinese_str)
                for k = 1, #c_items - 1 do
                    tokens[#tokens + 1] = c_items[k] .. c_items[k + 1]
                end
                if #c_items == 1 then
                    tokens[#tokens + 1] = c_items[1]
                end
                i = j
            else
                -- 标点/符号：跳过
                i = i + 1
            end
        end
    end

    return tokens
end

-- ==================== 构建 BM25 索引 ====================

function bm25_search.build(cards)
    local index = {
        postings = {},     -- term -> { doc_ids = {}, tfs = {} }
        doc_lengths = {},  -- cid -> token_count
        total_docs = 0,
        avgdl = 0,
    }

    local total_tokens = 0
    local doc_count = 0

    for cid, card in pairs(cards) do
        local text_parts = {}
        -- 卡名重复 2 次，增强卡名在 BM25 中的权重（精确卡名检索更优）
        for _, field in ipairs({"cn_name", "sc_name", "md_name", "nwbbs_n", "cnocg_n"}) do
            if card[field] then
                text_parts[#text_parts + 1] = card[field]
                text_parts[#text_parts + 1] = card[field]
            end
        end
        if card.text then
            if card.text.types then text_parts[#text_parts + 1] = card.text.types end
            if card.text.pdesc then text_parts[#text_parts + 1] = card.text.pdesc end
            if card.text.desc then text_parts[#text_parts + 1] = card.text.desc end
        end

        local full_text = table.concat(text_parts, " ")
        local tokens = tokenize(full_text)

        index.doc_lengths[cid] = #tokens
        total_tokens = total_tokens + #tokens
        doc_count = doc_count + 1

        -- 统计词频
        local tf = {}
        for _, token in ipairs(tokens) do
            tf[token] = (tf[token] or 0) + 1
        end

        -- 写入倒排表
        for token, count in pairs(tf) do
            if not index.postings[token] then
                index.postings[token] = { doc_ids = {}, tfs = {} }
            end
            local p = index.postings[token]
            p.doc_ids[#p.doc_ids + 1] = cid
            p.tfs[#p.tfs + 1] = count
        end
    end

    index.total_docs = doc_count
    index.avgdl = doc_count > 0 and total_tokens / doc_count or 0

    return index
end

-- ==================== BM25 打分 ====================

local K1 = 1.2
local B = 0.75

function bm25_search.search(index, query_terms, opts)
    opts = opts or {}
    local top_k = opts.top_k or 30
    local filter = opts.filter

    local scores = {}  -- cid -> score

    for _, term in ipairs(query_terms) do
        local posting = index.postings[term]
        if posting then
            local df = #posting.doc_ids
            local idf = math.log((index.total_docs - df + 0.5) / (df + 0.5) + 1)

            for i = 1, #posting.doc_ids do
                local cid = posting.doc_ids[i]
                local tf = posting.tfs[i]
                local dl = index.doc_lengths[cid] or index.avgdl

                if not filter or filter(cid) then
                    local score = idf * (tf * (K1 + 1)) / (tf + K1 * (1 - B + B * dl / (index.avgdl or 1)))
                    scores[cid] = (scores[cid] or 0) + score
                end
            end
        end
    end

    -- 排序
    local results = {}
    for cid, score in pairs(scores) do
        results[#results + 1] = { card_id = cid, score = score }
    end
    table.sort(results, function(a, b) return a.score > b.score end)

    -- 取 Top-K
    local top = {}
    for i = 1, math.min(top_k, #results) do
        top[i] = results[i]
    end
    return top
end

-- ==================== 加载/反序列化 ====================

function bm25_search.load(json_data)
    return json_data
end

bm25_search.tokenize = tokenize
bm25_search.split_chars = split_chars
bm25_search.is_chinese_str = is_chinese_str
bm25_search.VOCAB = VOCAB

return bm25_search