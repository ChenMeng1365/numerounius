--[[
    graph_search.lua - 步骤 6：图谱扩展检索
    沿卡名引用图谱扩展相关卡片

    API:
        graph_search.load(graph_data)
        graph_search.expand(card_ids, opts) -> related_ids[]
        graph_search.get_mentions(card_id) -> ids[]
        graph_search.get_mentioned_by(card_id) -> ids[]
--]]

local graph_search = {}

local graph = {}

-- ==================== 加载图谱 ====================

function graph_search.load(graph_data)
    graph = graph_data.graph or graph_data
end

-- ==================== 获取引用 ====================

function graph_search.get_mentions(card_id)
    local node = graph[card_id]
    if not node then return {} end
    return node.mentions or {}
end

function graph_search.get_mentioned_by(card_id)
    local node = graph[card_id]
    if not node then return {} end
    return node.mentioned_by or {}
end

-- ==================== 图谱扩展 ====================

function graph_search.expand(card_ids, opts)
    opts = opts or {}
    local max_depth = opts.max_depth or 2
    local max_per_hop = opts.max_per_hop or 5
    local max_total = opts.max_total or 15

    local visited = {}
    local results = {}
    local queue = {}

    -- 初始化队列
    for _, id in ipairs(card_ids) do
        queue[#queue + 1] = { id = id, depth = 0 }
        visited[id] = true
    end

    -- BFS 遍历
    while #queue > 0 and #results < max_total do
        local current = table.remove(queue, 1)
        if current.depth < max_depth then
            -- 获取引用的卡
            local mentions = graph_search.get_mentions(current.id)
            local count = 0
            for _, target_id in ipairs(mentions) do
                if not visited[target_id] and count < max_per_hop then
                    visited[target_id] = true
                    results[#results + 1] = {
                        card_id = target_id,
                        from = current.id,
                        depth = current.depth + 1,
                    }
                    queue[#queue + 1] = { id = target_id, depth = current.depth + 1 }
                    count = count + 1
                    if #results >= max_total then break end
                end
            end

            -- 也获取被引用的卡（反向引用）
            local mentioned_by = graph_search.get_mentioned_by(current.id)
            count = 0
            for _, source_id in ipairs(mentioned_by) do
                if not visited[source_id] and count < max_per_hop then
                    visited[source_id] = true
                    results[#results + 1] = {
                        card_id = source_id,
                        from = current.id,
                        depth = current.depth + 1,
                    }
                    queue[#queue + 1] = { id = source_id, depth = current.depth + 1 }
                    count = count + 1
                    if #results >= max_total then break end
                end
            end
        end
    end

    return results
end

return graph_search
