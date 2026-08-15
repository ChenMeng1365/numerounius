--[[
    card.lua - 单卡查询接口
    API: GET /api/v0/card/:cardId
    功能: 获取指定 ID（密码）的卡片信息
--]]

local pkg = (...):match("^(.-%.api)%.")
local http = require(pkg .. ".http")
local json = require(pkg .. ".json")

local card = {}

--[[
    获取单张卡片信息
    @param card_id   卡片密码 (number 或 string，如 16178681)
    @param opts      可选参数 table:
                       show      - "all" 时返回完整信息
                       callback  - JSONP 回调函数名
    @return card_info(table), error(string|nil)
--]]
function card.get(card_id, opts)
    opts = opts or {}
    local path = "/api/v0/card/" .. tostring(card_id)

    local params = {}
    if opts.show then params.show = opts.show end
    if opts.callback then params.callback = opts.callback end

    if next(params) then
        local query = http.build_query(params)
        path = path .. query
    end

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
    获取完整卡片信息（便捷方法）
    @param card_id   卡片密码
    @return card_info(table), error(string|nil)
--]]
function card.get_full(card_id)
    return card.get(card_id, { show = "all" })
end

return card
