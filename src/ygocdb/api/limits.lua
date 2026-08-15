--[[
    limits.lua - 禁限卡表接口
    API: GET /api/v0/limits.json
    功能: 获取日文/英文/简体中文当前禁限卡表，可选历史卡表
--]]

local pkg = (...):match("^(.-%.api)%.")
local http = require(pkg .. ".http")
local json = require(pkg .. ".json")

local limits = {}

--[[
    获取当前禁限卡表
    @param opts  可选参数 table:
                    show  - "all" 时追加所有历史禁限卡表
    @return limits_table(table), error(string|nil)
--]]
function limits.get(opts)
    opts = opts or {}
    local path = "/api/v0/limits.json"
    if opts.show == "all" then
        path = path .. "?show=all"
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
    获取当前禁限卡表（不含历史）
    @return limits_table(table), error(string|nil)
--]]
function limits.current()
    return limits.get()
end

--[[
    获取所有禁限卡表（含历史）
    @return limits_table(table), error(string|nil)
        返回值含 old 字段，按语种和生效日期保存所有历史卡表
--]]
function limits.history()
    return limits.get({ show = "all" })
end

return limits
