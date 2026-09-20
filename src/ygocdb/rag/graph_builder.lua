--[[
    graph_builder.lua - 步骤 3：卡名引用图谱
    从效果文本中提取「卡名」引用，构建邻接表和卡名倒排表

    API:
        graph_builder.build(cards) -> { graph, name_index }
--]]

local graph_builder = {}

-- ==================== 提取「卡名」引用 ====================
-- 「」是多字节 UTF-8 字符，不能用 [^」] 模式（按字节排除会截断中文）
-- 改用 find 逐个定位 「 和 」 的位置来提取

local function extract_references(text)
    local refs = {}
    if not text then return refs end
    local pos = 1
    while true do
        local start = text:find("「", pos, true)
        if not start then break end
        local stop = text:find("」", start + 3, true)  -- 「 是 3 字节
        if not stop then break end
        -- 提取 「 和 」 之间的文本
        local ref = text:sub(start + 3, stop - 1)
        if ref and ref ~= "" then
            refs[#refs + 1] = ref
        end
        pos = stop + 3  -- 」 也是 3 字节，从后面继续找
    end
    return refs
end

-- ==================== 构建卡名倒排表 ====================

local function build_name_index(cards)
    local name_index = {}

    local name_fields = {
        "cn_name", "sc_name", "md_name",
        "nwbbs_n", "cnocg_n", "jp_name", "en_name",
    }

    for cid, card in pairs(cards) do
        for _, field in ipairs(name_fields) do
            local name = card[field]
            if name and name ~= "" then
                if not name_index[name] then
                    name_index[name] = {}
                end
                -- 避免重复
                local exists = false
                for _, existing_cid in ipairs(name_index[name]) do
                    if existing_cid == cid then
                        exists = true
                        break
                    end
                end
                if not exists then
                    name_index[name][#name_index[name] + 1] = cid
                end
            end
        end
    end

    return name_index
end

-- ==================== 构建引用图谱 ====================

function graph_builder.build(cards)
    -- 1. 构建卡名倒排表
    local name_index = build_name_index(cards)

    -- 2. 构建邻接表
    local graph = {}
    local unresolved = {}

    for cid, card in pairs(cards) do
        local text = card.text or {}
        local full_text = (text.pdesc or "") .. " " .. (text.desc or "")
        local refs = extract_references(full_text)

        if not graph[cid] then
            graph[cid] = { mentions = {}, mentioned_by = {} }
        end

        for _, ref_name in ipairs(refs) do
            local target_cids = name_index[ref_name]
            if target_cids then
                -- 能命中具体卡 → 建 card→card 边
                for _, target_cid in ipairs(target_cids) do
                    -- 避免自引用
                    if target_cid ~= cid then
                        local exists = false
                        for _, m in ipairs(graph[cid].mentions) do
                            if m == target_cid then exists = true break end
                        end
                        if not exists then
                            graph[cid].mentions[#graph[cid].mentions + 1] = target_cid
                        end
                        -- 反向边
                        if not graph[target_cid] then
                            graph[target_cid] = { mentions = {}, mentioned_by = {} }
                        end
                        local exists_back = false
                        for _, m in ipairs(graph[target_cid].mentioned_by) do
                            if m == cid then exists_back = true break end
                        end
                        if not exists_back then
                            graph[target_cid].mentioned_by[#graph[target_cid].mentioned_by + 1] = cid
                        end
                    end
                end
            else
                -- 无法命中 → 记录为 unresolved
                if not unresolved[cid] then
                    unresolved[cid] = {}
                end
                local exists = false
                for _, u in ipairs(unresolved[cid]) do
                    if u == ref_name then exists = true break end
                end
                if not exists then
                    unresolved[cid][#unresolved[cid] + 1] = ref_name
                end
            end
        end
    end

    -- 统计
    local edge_count = 0
    for cid, node in pairs(graph) do
        edge_count = edge_count + #node.mentions
    end

    return {
        graph = graph,
        name_index = name_index,
        unresolved = unresolved,
        stats = {
            node_count = (function()
                local n = 0; for _ in pairs(graph) do n = n + 1 end; return n
            end)(),
            edge_count = edge_count,
            unresolved_count = (function()
                local n = 0; for _ in pairs(unresolved) do n = n + 1 end; return n
            end)(),
        },
    }
end

return graph_builder
