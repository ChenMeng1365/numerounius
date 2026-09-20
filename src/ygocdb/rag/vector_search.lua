--[[
    vector_search.lua - 步骤 6：向量余弦检索
    加载预计算的 BGE-M3 向量，做余弦相似度检索

    API:
        vector_search.load(vector_path, index_path)
        vector_search.search(query_vector, opts) -> results[]
        vector_search.cosine(a, b) -> number
--]]

local vector_search = {}

local vectors = {}       -- 二维数组: vectors[row] = {float, float, ...}
local index_map = {}     -- card_id -> row
local reverse_map = {}   -- row -> card_id
local dim = 1024

-- ==================== 加载向量文件 ====================

function vector_search.load(vector_path, index_path)
    -- 加载向量索引映射 (JSON)
    local f = io.open(index_path, "r")
    if not f then return nil, "cannot open index file: " .. index_path end
    local index_text = f:read("*a")
    f:close()

    -- 简易 JSON 解析（使用项目自带 json.lua）
    local pkg = "ygocdb.api"
    local json = require(pkg .. ".json")
    local index_data = json.decode(index_text)
    if not index_data then
        return nil, "failed to parse index JSON"
    end

    -- 构建 card_id -> row 映射
    for card_id, info in pairs(index_data) do
        if type(info) == "table" and info.row and info.status ~= "deprecated" then
            index_map[card_id] = info.row
            reverse_map[info.row] = card_id
        elseif type(info) == "number" then
            -- 兼容旧格式: {"card_id": row_number}
            index_map[card_id] = info
            reverse_map[info] = card_id
        end
    end

    -- 加载向量二进制文件 (float32 小端序, 头部 8 字节为 n×dim)
    f = io.open(vector_path, "rb")
    if not f then return nil, "cannot open vector file: " .. vector_path end

    -- 跳过文件头（n, dim 各 4 字节小端无符号）
    local header = f:read(8)
    if header and #header == 8 then
        local n, d = string.unpack("<II", header)
        if d and d > 0 then dim = d end
    end

    local count = 0
    for _, row in pairs(index_map) do
        if row > count then count = row end
    end
    count = count + 1

    -- float32 小端解码（IEEE 754）
    local function decode_float32(b1, b2, b3, b4)
        local mantissa = b1 + b2 * 256 + (b3 % 128) * 65536
        local exp = (b4 % 128) * 2 + (b3 >= 128 and 1 or 0)
        local sign = b4 >= 128 and -1 or 1
        if exp == 0 then
            if mantissa == 0 then return sign * 0.0 end
            return sign * mantissa * 2 ^ (-126 - 23)  -- 次规格数
        elseif exp == 255 then
            return mantissa == 0 and sign * math.huge or (0 / 0)
        end
        return sign * (1 + mantissa / 8388608) * 2 ^ (exp - 127)
    end

    for i = 0, count - 1 do
        local bytes = f:read(dim * 4)
        if not bytes or #bytes < dim * 4 then break end
        local vec = {}
        for j = 1, dim do
            local b1, b2, b3, b4 = bytes:byte(j * 4 - 3, j * 4)
            vec[j] = decode_float32(b1, b2, b3, b4)
        end
        vectors[i] = vec
    end
    f:close()

    local loaded = 0
    for _ in pairs(vectors) do loaded = loaded + 1 end
    return loaded
end

-- ==================== 余弦相似度 ====================

function vector_search.cosine(a, b)
    local dot, norm_a, norm_b = 0.0, 0.0, 0.0
    for i = 1, dim do
        local av = a[i] or 0.0
        local bv = b[i] or 0.0
        dot = dot + av * bv
        norm_a = norm_a + av * av
        norm_b = norm_b + bv * bv
    end
    if norm_a == 0 or norm_b == 0 then return 0 end
    return dot / (math.sqrt(norm_a) * math.sqrt(norm_b))
end

-- ==================== 向量检索 ====================

function vector_search.search(query_vec, opts)
    opts = opts or {}
    local top_k = opts.top_k or 30
    local filter = opts.filter  -- function(card_id) -> boolean

    local scores = {}
    for row, vec in pairs(vectors) do
        local card_id = reverse_map[row]
        if card_id and (not filter or filter(card_id)) then
            local score = vector_search.cosine(query_vec, vec)
            scores[#scores + 1] = { card_id = card_id, score = score, row = row }
        end
    end

    -- 排序
    table.sort(scores, function(a, b) return a.score > b.score end)

    -- 取 Top-K
    local results = {}
    for i = 1, math.min(top_k, #scores) do
        results[i] = scores[i]
    end
    return results
end

-- ==================== 加载状态 ====================

function vector_search.is_loaded()
    local count = 0
    for _ in pairs(vectors) do count = count + 1 end
    return count > 0
end

-- ==================== 获取向量 ====================

function vector_search.get_vector(card_id)
    local row = index_map[card_id]
    if not row then return nil end
    return vectors[row]
end

return vector_search
