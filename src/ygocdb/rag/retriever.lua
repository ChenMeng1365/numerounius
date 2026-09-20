--[[
    retriever.lua - 步骤 6：混合检索引擎
    融合向量检索、BM25 关键词检索、图谱扩展，支持元数据过滤和子句级精排

    API:
        retriever.init(config)
        retriever.search(query, opts) -> results[]
        retriever.reload()
--]]

local retriever = {}

local pkg = (...):match("^(.-%.rag)")
local vector_search = require(pkg .. ".vector_search")
local bm25_search = require(pkg .. ".bm25_search")
local graph_search = require(pkg .. ".graph_search")

local initialized = false
local cards_data = {}       -- cid -> card
local name_index = {}       -- name -> cid[]
local bm25_index = nil      -- BM25 索引（构建或加载后的结构）
local init_config = nil     -- 保存 init 配置，供 reload 使用

-- ==================== 卡名提取 ====================

-- 从查询中提取卡名（「」引用优先，其次按 name_index 匹配最长子串）
local function extract_card_names(query, idx)
    local found = {}
    if not idx then return found end

    -- 1. 「」引用的卡名
    local pos = 1
    while true do
        local s = query:find("「", pos, true)
        if not s then break end
        local e = query:find("」", s + 1, true)
        if not e then break end
        local name = query:sub(s + 3, e - 1)  -- 「为3字节UTF-8
        if idx[name] then found[name] = true end
        pos = e + 1
    end

    -- 2. 无引用时，尝试匹配查询中的卡名子串（最长优先）
    if next(found) == nil then
        local names = {}
        for name in pairs(idx) do
            if #name >= 2 and query:find(name, 1, true) then
                names[#names + 1] = name
            end
        end
        -- 按长度降序，优先长的卡名
        table.sort(names, function(a, b) return #a > #b end)
        for i = 1, math.min(5, #names) do
            found[names[i]] = true
        end
    end

    return found
end

-- ==================== 查询类型判断 ====================

local function classify_query(query, idx)
    -- 检查是否精确匹配卡名
    if idx and idx[query] then
        return "single_card"
    end
    -- 检查是否包含疑问词
    local question_words = {"能不能", "是否", "怎么", "可以吗", "能否", "怎样", "如何", "什么时候"}
    for _, w in ipairs(question_words) do
        if query:find(w, 1, true) then
            return "interaction"
        end
    end
    return "effect_search"
end

-- ==================== 查询权重 ====================

local WEIGHTS = {
    single_card    = { vector = 0.2, bm25 = 0.7, graph = 0.1 },
    effect_search  = { vector = 0.6, bm25 = 0.2, graph = 0.2 },
    interaction    = { vector = 0.3, bm25 = 0.2, graph = 0.5 },
}

-- ==================== 归一化 ====================

local function normalize_scores(results, key)
    if #results == 0 then return results end
    local max_score = results[1][key] or 1
    if max_score == 0 then max_score = 1 end
    for _, r in ipairs(results) do
        r[key] = r[key] / max_score
    end
    return results
end

-- ==================== 初始化 ====================

function retriever.init(config)
    config = config or {}
    init_config = config

    -- 加载卡片数据
    if config.cards_path then
        local f = io.open(config.cards_path, "r")
        if f then
            local json = require("ygocdb.api.json")
            cards_data = json.decode(f:read("*a")) or {}
            f:close()
        end
    end

    -- 加载卡名索引
    if config.name_index_path then
        local f = io.open(config.name_index_path, "r")
        if f then
            local json = require("ygocdb.api.json")
            name_index = json.decode(f:read("*a")) or {}
            f:close()
        end
    end

    -- 加载向量索引
    if config.vector_path and config.vector_index_path then
        vector_search.load(config.vector_path, config.vector_index_path)
    end

    -- 加载 BM25 索引
    if config.bm25_path then
        local f = io.open(config.bm25_path, "r")
        if f then
            local json = require("ygocdb.api.json")
            local bm25_data = json.decode(f:read("*a"))
            f:close()
            bm25_index = bm25_search.load(bm25_data)
        end
    end

    -- 加载图谱
    if config.graph_path then
        local f = io.open(config.graph_path, "r")
        if f then
            local json = require("ygocdb.api.json")
            local graph_data = json.decode(f:read("*a"))
            f:close()
            graph_search.load(graph_data)
        end
    end

    initialized = true
    return true
end

-- ==================== 子句级精排 ====================

-- 为卡片挑选与查询最相关的子句（用于 Prompt 组装，减少噪声）
local function pick_relevant_clauses(card, query_terms)
    if not card or not card.clauses or #card.clauses == 0 then return {} end

    local scored = {}
    for _, clause in ipairs(card.clauses) do
        local score = 0
        local text = clause.text or ""
        for _, term in ipairs(query_terms or {}) do
            if term and #term > 1 and text:find(term, 1, true) then
                score = score + 1
            end
        end
        if score > 0 then
            scored[#scored + 1] = { clause = clause, score = score }
        end
    end
    table.sort(scored, function(a, b) return a.score > b.score end)

    local results = {}
    for i = 1, math.min(3, #scored) do
        results[i] = scored[i].clause
    end
    return results
end

-- ==================== 查询向量桥接（HTTP 常驻服务优先，Python 子进程回退） ====================

-- 本地辅助：命令行字符串引号包裹（仅当含空格时需要，避免 popen 解析问题）
local function string_quote(s)
    s = tostring(s)
    if s:find(" ") then
        return '"' .. s .. '"'
    end
    return s
end

-- 可缓存最近一次查询向量避免重复计算（同一会话连续查询）
local embed_cache = { query = nil, vec = nil }

-- 方式 A：HTTP 常驻服务（embed_server.py，模型常驻内存，秒回）
local function embed_query_server(query, cfg)
    if not cfg.embed_server then
        return nil, "embed_server not configured"
    end
    if embed_cache.query == query then
        return embed_cache.vec
    end

    local http = require("ygocdb.api.http")
    local json = require("ygocdb.api.json")
    local body = json.encode({ text = query })
    local headers = { ["Content-Type"] = "application/json" }
    local url = cfg.embed_server .. "/embed"

    local response, err, status = http.request("POST", url, body, headers)
    if not response or response == "" then
        return nil, err or ("embed server error (status=" .. tostring(status) .. ")")
    end
    local ok, data = pcall(json.decode, response)
    if not ok or not data or not data.vector then
        return nil, "embed server response invalid"
    end
    embed_cache.query = query
    embed_cache.vec = data.vector
    return data.vector
end

-- 方式 B：Python 子进程（embed_query.py，首次加载模型约 5-10 秒）
local function embed_query_python(query, cfg)
    if not cfg.python_path or not cfg.embed_script then
        return nil, "python_path / embed_script not configured"
    end
    if embed_cache.query == query then
        return embed_cache.vec
    end

    -- 写入临时查询文件（避免命令行中文乱码）
    local tmp_file = ".temp/embed_query_input.txt"
    local f = io.open(tmp_file, "w")
    if not f then return nil, "cannot write query temp file" end
    f:write(query)
    f:close()

    local out_file = ".temp/embed_query_output.json"
    local cmd = string.format("%s %s -f %s -o %s",
        string_quote(cfg.python_path), string_quote(cfg.embed_script),
        string_quote(tmp_file), string_quote(out_file))
    local pipe = io.popen(cmd, "r")
    if not pipe then return nil, "cannot start python" end
    pipe:read("*a")
    pipe:close()

    local of = io.open(out_file, "r")
    if not of then return nil, "embed script produced no output" end
    local json = require("ygocdb.api.json")
    local data = json.decode(of:read("*a"))
    of:close()
    if not data or not data.vector then
        return nil, "embed script output invalid"
    end
    embed_cache.query = query
    embed_cache.vec = data.vector
    return data.vector
end

-- 统一查询向量入口：opts.query_vec > HTTP 服务 > Python 子进程
local function get_query_vector(query, opts, cfg)
    if opts.query_vec then return opts.query_vec end
    local vec, err = embed_query_server(query, cfg)
    if vec then return vec end
    -- 服务不可用时静默回退子进程
    return embed_query_python(query, cfg)
end

-- ==================== 混合检索 ====================

function retriever.search(query, opts)
    opts = opts or {}
    local top_k = opts.top_k or 10

    if not initialized then
        return nil, "retriever not initialized, call retriever.init() first"
    end

    -- 1. 判断查询类型
    local query_type = classify_query(query, name_index)

    -- 1.5 提取查询中的卡名（交互/效果查询提升命中）
    local named_cards = extract_card_names(query, name_index)

    local weights = WEIGHTS[query_type]

    -- 2. BM25 检索
    local bm25_results = {}
    if bm25_index then
        local query_terms = bm25_search.tokenize(query)
        bm25_results = bm25_search.search(bm25_index, query_terms, {top_k = 30, filter = opts.filter})
    end
    normalize_scores(bm25_results, "score")

    -- 3. 向量检索（如果向量已加载）
    local vector_results = {}
    if vector_search.is_loaded() then
        local query_vec = get_query_vector(query, opts, init_config)
        if query_vec then
            vector_results = vector_search.search(query_vec, {top_k = 30, filter = opts.filter})
        end
    end
    normalize_scores(vector_results, "score")

    -- 4. 融合分数
    local merged = {}
    local seen = {}

    for _, r in ipairs(vector_results) do
        seen[r.card_id] = (seen[r.card_id] or 0) + weights.vector * r.score
    end
    for _, r in ipairs(bm25_results) do
        seen[r.card_id] = (seen[r.card_id] or 0) + weights.bm25 * r.score
    end

    -- 4.5 卡名精确命中加成（查询中直接提到的卡，如「灰流丽」）
    for name, _ in pairs(named_cards) do
        for _, cid in ipairs(name_index[name] or {}) do
            seen[cid] = (seen[cid] or 0) + 1.0 -- 强力加成，确保前置
        end
    end

    -- 5. 图谱扩展
    local seed_ids = {}
    for i = 1, math.min(5, #vector_results) do
        seed_ids[#seed_ids + 1] = vector_results[i].card_id
    end
    for i = 1, math.min(5, #bm25_results) do
        seed_ids[#seed_ids + 1] = bm25_results[i].card_id
    end

    local graph_results = graph_search.expand(seed_ids, {max_depth = 2, max_total = 10})
    for _, gr in ipairs(graph_results) do
        seen[gr.card_id] = (seen[gr.card_id] or 0) + weights.graph * (0.5 / gr.depth)
    end

    -- 6. 排序输出
    local final = {}
    for card_id, score in pairs(seen) do
        final[#final + 1] = { card_id = card_id, score = score }
    end
    table.sort(final, function(a, b) return a.score > b.score end)

    -- 7. 回填卡片数据 + 子句级精排
    local query_terms = bm25_index and bm25_search.tokenize(query) or {}
    local results = {}
    for i = 1, math.min(top_k, #final) do
        local cid = final[i].card_id
        local item = {
            card_id = cid,
            score = final[i].score,
            card = cards_data[cid],
        }
        -- 子句级精排：只保留与查询相关的子句（供 Prompt 组装）
        if item.card then
            item.relevant_clauses = pick_relevant_clauses(item.card, query_terms)
        end
        results[i] = item
    end

    return results, query_type
end

-- ==================== 重载索引 ====================

function retriever.reload()
    -- 重新加载所有索引文件
    if not init_config then return false, "retriever not initialized" end
    initialized = false
    cards_data = {}
    name_index = {}
    bm25_index = nil
    return retriever.init(init_config)
end

return retriever
