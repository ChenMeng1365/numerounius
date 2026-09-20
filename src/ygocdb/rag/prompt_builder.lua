--[[
    prompt_builder.lua - 步骤 7：知识组装与 Prompt 工程
    将检索结果 + 游戏规则组装成结构化 LLM Prompt

    API:
        prompt_builder.format_card(card) -> string
        prompt_builder.build(query, results, query_type) -> prompt
--]]

local prompt_builder = {}

-- ==================== 格式化卡片知识块 ====================

function prompt_builder.format_card(card, relevant_clauses)
    local lines = {}

    -- 卡片标题
    local name = card.cn_name or card.md_name or card.nwbbs_n or "?"
    local id = card.id or "?"
    local cid = card.cid or "?"
    lines[#lines + 1] = string.format("【卡片】%s (ID: %s, cid: %s)", name, id, cid)

    -- 类型标签
    if card.text and card.text.types then
        lines[#lines + 1] = string.format("【类型】%s", card.text.types)
    end

    -- 系列
    if card.archetype_codes and #card.archetype_codes > 0 then
        lines[#lines + 1] = "【系列】" .. table.concat(card.archetype_codes, ", ")
    end

    -- 效果文本
    if relevant_clauses and #relevant_clauses > 0 then
        -- 只输出相关子句
        for _, clause in ipairs(relevant_clauses) do
            local source_label = clause.source == "pdesc" and "灵摆效果" or "怪兽效果"
            lines[#lines + 1] = string.format("【%s%s】%s", source_label, clause.marker, clause.text)
        end
    else
        -- 输出完整效果
        if card.text then
            if card.text.pdesc and card.text.pdesc ~= "" then
                lines[#lines + 1] = "【灵摆效果】" .. card.text.pdesc
            end
            if card.text.desc and card.text.desc ~= "" then
                lines[#lines + 1] = "【怪兽效果】" .. card.text.desc
            end
        end
    end

    -- 引用卡名（用 find 定位「」避免字节截断 UTF-8）
    local refs = {}
    if card.text then
        local full = (card.text.pdesc or "") .. " " .. (card.text.desc or "")
        local pos = 1
        while true do
            local s = full:find("「", pos, true)
            if not s then break end
            local e = full:find("」", s + 1, true)
            if not e then break end
            local ref = full:sub(s + 3, e - 1)  -- 「为3字节UTF-8
            local exists = false
            for _, r in ipairs(refs) do if r == ref then exists = true break end end
            if not exists then refs[#refs + 1] = ref end
            pos = e + 1
        end
    end
    if #refs > 0 then
        lines[#lines + 1] = "【引用卡名】" .. table.concat(
            (function() local t = {}; for i, r in ipairs(refs) do t[i] = "「" .. r .. "」" end; return t end)(),
            " "
        )
    end

    return table.concat(lines, "\n")
end

-- ==================== 加载规则知识库 ====================

local rules = nil

local function load_rules(path)
    if rules then return rules end
    path = path or "data/rules.json"
    local f = io.open(path, "r")
    if not f then return {} end
    local json = require("ygocdb.api.json")
    rules = json.decode(f:read("*a")) or {}
    f:close()
    return rules
end

-- ==================== 构建单卡查询 Prompt ====================

function prompt_builder.build_single_card(query, card)
    local card_text = prompt_builder.format_card(card)
    return string.format(
        "你是游戏王卡片专家。以下是用户查询的卡片信息，请整理输出。\n\n" ..
        "检索到的卡片：\n%s\n\n" ..
        "用户问题：%s",
        card_text, query
    )
end

-- ==================== 构建效果搜索 Prompt ====================

function prompt_builder.build_effect_search(query, cards)
    local blocks = {}
    for i, item in ipairs(cards) do
        if i > 10 then break end
        blocks[i] = prompt_builder.format_card(item.card or item, item.relevant_clauses)
    end
    local card_text = table.concat(blocks, "\n\n")
    return string.format(
        "你是游戏王卡片专家。以下是检索到的最相关卡片，请整理输出。\n\n" ..
        "检索到的卡片（按相关性排序）：\n%s\n\n" ..
        "用户问题：%s",
        card_text, query
    )
end

-- ==================== 构建交互推理 Prompt ====================

function prompt_builder.build_interaction(query, cards)
    local blocks = {}
    for i, item in ipairs(cards) do
        if i > 5 then break end
        blocks[i] = prompt_builder.format_card(item.card or item, item.relevant_clauses)
    end
    local card_text = table.concat(blocks, "\n\n")

    -- 加载相关规则
    local rules = load_rules()
    local rules_text = ""
    for category, items in pairs(rules) do
        rules_text = rules_text .. string.format("\n### %s\n", category)
        for term, desc in pairs(items) do
            rules_text = rules_text .. string.format("- **%s**: %s\n", term, desc)
        end
    end

    return string.format(
        "你是游戏王规则专家。请基于以下信息，逐步推理回答用户问题。\n\n" ..
        "## 游戏规则参考\n%s\n\n" ..
        "## 涉及卡片信息\n%s\n\n" ..
        "## 推理要求\n" ..
        "请按以下步骤回答：\n" ..
        "1. 确认每张卡的卡片类型和效果类型\n" ..
        "2. 分析效果的发动条件和时机\n" ..
        "3. 逐条判断效果是否满足触发条件\n" ..
        "4. 如涉及连锁，分析连锁顺序和时点\n" ..
        "5. 给出最终结论，标注依据\n\n" ..
        "用户问题：%s",
        rules_text, card_text, query
    )
end

-- ==================== 统一构建入口 ====================

function prompt_builder.build(query, results, query_type)
    if query_type == "single_card" then
        return prompt_builder.build_single_card(query, results[1] and results[1].card or results[1])
    elseif query_type == "interaction" then
        return prompt_builder.build_interaction(query, results)
    else
        return prompt_builder.build_effect_search(query, results)
    end
end

return prompt_builder
