--[[
    changelog.lua - 卡片 ID 变更记录接口
    API: GET /api/v0/idChangelog.jsonp
    API: GET /api/v0/idChangelogArray.jsonp
    API: GET /api/v0/idChangelog.txt
    功能: 获取先行卡临时 ID 到实际密码的变更记录
--]]

local pkg = (...):match("^(.-%.api)%.")
local http = require(pkg .. ".http")
local json = require(pkg .. ".json")

local changelog = {}

--[[ JSONP 响应中提取 JSON 部分的辅助函数 ]]
local function strip_jsonp(text)
    -- 移除 JSONP 回调包裹: callback({...});
    local inner = text:match("^[^{%[]*(.*)[^}%]]*$")
    if inner then
        -- 尝试匹配 callback( ... ) 格式
        local body = text:match("%(.*%)")
        if body then
            body = body:gsub("^%(", ""):gsub("%);?$", ""):gsub("%)$", "")
            return body
        end
    end
    return text
end

--[[
    获取 ID 变更记录 (JSON 格式)
    @param opts  可选参数 table:
                    callback  - JSONP 回调函数名
    @return mapping(table), error(string|nil)
        mapping 为旧 ID -> 新 ID 的映射表
--]]
function changelog.get_json(opts)
    opts = opts or {}
    local path = "/api/v0/idChangelog.jsonp"
    if opts.callback then
        path = path .. "?callback=" .. http.url_encode(opts.callback)
    end

    local data, err = http.get(path)
    if not data then
        return nil, err
    end

    -- 如果有 JSONP 包裹，去掉外层回调
    local json_str = strip_jsonp(data)
    local ok, result = pcall(json.decode, json_str)
    if not ok then
        return nil, "JSON decode failed: " .. result
    end

    return result, nil
end

--[[
    获取 ID 变更记录 (数组格式)
    @param opts  可选参数 table:
                    callback  - JSONP 回调函数名
    @return array_data(table), error(string|nil)
        array_data 包含两个等长数组: old_ids 和 new_ids
--]]
function changelog.get_array(opts)
    opts = opts or {}
    local path = "/api/v0/idChangelogArray.jsonp"
    if opts.callback then
        path = path .. "?callback=" .. http.url_encode(opts.callback)
    end

    local data, err = http.get(path)
    if not data then
        return nil, err
    end

    local json_str = strip_jsonp(data)
    local ok, result = pcall(json.decode, json_str)
    if not ok then
        return nil, "JSON decode failed: " .. result
    end

    return result, nil
end

--[[
    获取 ID 变更记录 (纯文本格式)
    @return text(string), error(string|nil)
        每行一条记录
--]]
function changelog.get_text()
    local data, err = http.get_text("/api/v0/idChangelog.txt")
    if not data then
        return nil, err
    end
    return data, nil
end

--[[
    查询指定旧 ID 对应的新 ID
    @param old_id  旧 ID (number 或 string)
    @return new_id(number|nil), error(string|nil)
--]]
function changelog.lookup(old_id)
    local mapping, err = changelog.get_json()
    if not mapping then
        return nil, err
    end

    local key = tostring(old_id)
    local new_id = mapping[key]
    if new_id then
        return new_id, nil
    end

    -- 尝试数值键
    for k, v in pairs(mapping) do
        if tostring(k) == tostring(old_id) then
            return v, nil
        end
    end

    return nil, "old ID not found: " .. tostring(old_id)
end

return changelog
