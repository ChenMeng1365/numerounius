--[[
    clause_splitter.lua - 步骤 2：效果文本拆分
    按 ①②③ 标记拆分卡片效果为独立子句，并做效果类型标注

    API:
        clause_splitter.split_card(card) -> clauses[]
        clause_splitter.split_all(cards) -> { cid = clauses[], ... }
--]]

local clause_splitter = {}

-- ==================== 子句标记 ====================

local CLAUSE_MARKERS = {"①","②","③","④","⑤","⑥","⑦","⑧","⑨","⑩"}

-- ==================== 效果类型关键词 ====================

local EFFECT_KEYWORDS = {
    summon        = {"特殊召唤", "从.*特殊召唤"},
    destroy       = {"破坏", "战斗破坏"},
    banish        = {"除外", "从游戏中除外"},
    negate        = {"无效", "不能发动", "效果无效"},
    send_graveyard = {"送去墓地", "送入墓地", "送去墓地"},
    draw          = {"抽卡", "从卡组抽"},
    search        = {"检索", "从卡组把.*加入手卡", "从卡组.*加入"},
    tribute       = {"解放", "作为解放"},
    fusion        = {"融合", "融合召唤"},
    synchro       = {"同调", "同调召唤"},
    xyz           = {"超量", "超量召唤", "XYZ"},
    link          = {"连接", "连接召唤"},
    pendulum      = {"灵摆", "灵摆召唤"},
    ritual        = {"仪式", "仪式召唤"},
    control       = {"控制权", "得到控制权"},
    flip          = {"翻转", "里侧表示", "表侧表示"},
    continuous    = {"只要", "持续"},
    trigger       = {"场合", "时才能发动"},
}

-- ==================== 拆分效果文本 ====================
-- 只有标记后紧跟冒号（：或:）时才认定为子句分隔符
-- 避免 "这个卡名的①②的灵摆效果" 这类引用被误拆

local function is_real_marker(text, pos, marker)
    -- 检查标记后面是否紧跟冒号（跳过可能的空白）
    local after = text:sub(pos + #marker)
    -- 跳过空白字节
    local i = 1
    while i <= #after and after:sub(i, i):byte() <= 32 do
        i = i + 1
    end
    -- 全角冒号 ：是 3 字节 (EF BC 9A)，半角冒号 : 是 1 字节 (3A)
    if after:sub(i):find("^：") or after:sub(i):find("^:") then
        return true
    end
    return false
end

local function split_text(text)
    if not text or text == "" then return {} end

    -- 检查是否有真正的标记（后跟冒号的 ①②③）
    local has_marker = false
    for _, m in ipairs(CLAUSE_MARKERS) do
        local pos = 1
        while pos do
            pos = text:find(m, pos, true)
            if pos then
                if is_real_marker(text, pos, m) then
                    has_marker = true
                    break
                end
                pos = pos + #m
            end
        end
        if has_marker then break end
    end

    if not has_marker then
        -- 无标记，整体作为一个子句
        return { {marker = "", text = text} }
    end

    -- 收集所有真正的标记位置
    local markers = {}  -- { pos, marker, text_pos_after_colon }
    for _, m in ipairs(CLAUSE_MARKERS) do
        local pos = 1
        while pos do
            pos = text:find(m, pos, true)
            if pos then
                if is_real_marker(text, pos, m) then
                    markers[#markers + 1] = { pos = pos, marker = m }
                end
                pos = pos + #m
            end
        end
    end

    -- 按位置排序
    table.sort(markers, function(a, b) return a.pos < b.pos end)

    if #markers == 0 then
        return { {marker = "", text = text} }
    end

    -- 检查标记前是否有前导文本（如 "这个卡名的①②的灵摆效果1回合各能使用1次。"）
    local first_marker_pos = markers[1].pos
    local prefix = text:sub(1, first_marker_pos - 1)
    local has_prefix = prefix:match("%S") ~= nil

    -- 构建子句
    local clauses = {}

    -- 前导文本作为无标记的说明子句
    if has_prefix then
        clauses[#clauses + 1] = {
            marker = "",
            text = prefix:gsub("^[%s]*", ""):gsub("%s*$", ""),
        }
    end

    -- 逐个标记提取子句
    for i, mk in ipairs(markers) do
        local start_pos = mk.pos + #mk.marker
        -- 跳过冒号（全角：3字节 / 半角:1字节）和空白
        while start_pos <= #text do
            local sub = text:sub(start_pos)
            if sub:find("^：") then
                start_pos = start_pos + 3   -- 全角冒号 3 字节
            elseif sub:find("^:") then
                start_pos = start_pos + 1   -- 半角冒号 1 字节
            elseif sub:sub(1, 1):byte() and sub:sub(1, 1):byte() <= 32 then
                start_pos = start_pos + 1   -- 空白
            else
                break
            end
        end

        -- 子句结束位置：下一个标记前，或文本末尾
        local end_pos
        if i < #markers then
            end_pos = markers[i + 1].pos - 1
        else
            end_pos = #text
        end

        local seg = text:sub(start_pos, end_pos):gsub("^[%s]*", ""):gsub("%s*$", "")
        if seg:match("%S") then
            clauses[#clauses + 1] = {
                marker = mk.marker,
                text = seg,
            }
        end
    end

    return clauses
end

-- ==================== 效果类型标注 ====================

local function classify_effect(clause_text)
    local types = {}
    for effect_type, patterns in pairs(EFFECT_KEYWORDS) do
        for _, pattern in ipairs(patterns) do
            if clause_text:find(pattern) then
                types[#types + 1] = effect_type
                break
            end
        end
    end
    if #types == 0 then
        types = {"other"}
    end
    return types
end

-- ==================== 拆分单张卡片 ====================

function clause_splitter.split_card(card)
    local text = card.text or {}
    local clauses = {}

    -- 拆分灵摆效果 (pdesc)
    local pdesc = text.pdesc or ""
    if pdesc:match("%S") then
        local parts = split_text(pdesc)
        for i, part in ipairs(parts) do
            clauses[#clauses + 1] = {
                source = "pdesc",
                clause_id = i,
                marker = part.marker,
                text = part.text,
                effect_types = classify_effect(part.text),
            }
        end
    end

    -- 拆分怪兽效果 (desc)
    local desc = text.desc or ""
    if desc:match("%S") then
        local parts = split_text(desc)
        for i, part in ipairs(parts) do
            clauses[#clauses + 1] = {
                source = "desc",
                clause_id = i,
                marker = part.marker,
                text = part.text,
                effect_types = classify_effect(part.text),
            }
        end
    end

    return clauses
end

-- ==================== 拆分全部卡片 ====================

function clause_splitter.split_all(cards)
    local result = {}
    for cid, card in pairs(cards) do
        -- 保留原始字段（含步骤 1 解码出的 card_type / attr_name 等）
        local entry = {}
        for k, v in pairs(card) do
            entry[k] = v
        end
        -- 新增 clauses 数组
        entry.clauses = clause_splitter.split_card(card)
        result[cid] = entry
    end
    return result
end

return clause_splitter
