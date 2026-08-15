--[[
    search.lua - 卡片搜索接口
    API: GET /api/v0/?search=:query
    功能: 按关键词搜索卡片，支持名称、效果文本、密码、cid
--]]

local pkg = (...):match("^(.-%.api)%.")
local http = require(pkg .. ".http")
local json = require(pkg .. ".json")

local search = {}

--[[
    搜索卡片
    @param query     搜索关键词
    @param opts      可选参数 table:
                       start     - 返回结果起始位置，默认 0
                       callback  - JSONP 回调函数名
    @return result_table(table), error(string|nil)
        result_table.result - 搜索结果数组
        result_table.next   - 下一页起始位置（0 表示无更多）
--]]
function search.cards(query, opts)
    opts = opts or {}
    local params = { search = query }
    if opts.start then params.start = tostring(opts.start) end
    if opts.callback then params.callback = opts.callback end

    local path = "/api/v0/" .. http.build_query(params)

    local data, err = http.get(path)
    if not data then
        return nil, err
    end

    local ok, result = pcall(json.decode, data)
    if not ok then
        return nil, "JSON decode failed: " .. result
    end

    return result, nil
end

--[[
    搜索所有匹配结果（自动分页）
    @param query     搜索关键词
    @return results(table), error(string|nil)
        results 为所有匹配卡片的数组
--]]
function search.all(query)
    local all_results = {}
    local start_pos = 0

    while true do
        local result, err = search.cards(query, { start = start_pos })
        if not result then
            return nil, err
        end

        if result.result then
            for _, card_info in ipairs(result.result) do
                all_results[#all_results + 1] = card_info
            end
        end

        if not result.next or result.next == 0 then
            break
        end
        start_pos = result.next
    end

    return all_results, nil
end

return search
