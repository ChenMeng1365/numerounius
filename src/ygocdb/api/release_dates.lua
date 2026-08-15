--[[
    release_dates.lua - 发售日期接口
    API: GET /api/v0/releaseDates.json
    功能: 获取所有卡片的 CID、ID 及日文/英文/简体中文首次发售信息
--]]

local pkg = (...):match("^(.-%.api)%.")
local http = require(pkg .. ".http")
local json = require(pkg .. ".json")

local release_dates = {}

--[[
    获取所有卡片的发售日期信息
    @return dates(array), error(string|nil)
        每个元素包含 cid, id, release 字段
        release 下按 jp/en/sc 语种分列
--]]
function release_dates.get_all()
    local data, err = http.get("/api/v0/releaseDates.json")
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
    获取指定 cid 的卡片发售日期
    @param cid  官方数据库唯一标识符
    @return release_info(table|nil), error(string|nil)
--]]
function release_dates.get_by_cid(cid)
    local all, err = release_dates.get_all()
    if not all then
        return nil, err
    end

    for _, item in ipairs(all) do
        if item.cid == cid then
            return item, nil
        end
    end

    return nil, "card not found for cid: " .. tostring(cid)
end

--[[
    获取指定语种的发售日期列表
    @param lang  语种代码 ("jp", "en", "sc")
    @return filtered(array), error(string|nil)
        仅包含有指定语种发售记录的卡片
--]]
function release_dates.get_by_language(lang)
    local all, err = release_dates.get_all()
    if not all then
        return nil, err
    end

    local filtered = {}
    for _, item in ipairs(all) do
        if item.release and item.release[lang] then
            filtered[#filtered + 1] = {
                cid = item.cid,
                id = item.id,
                release = item.release[lang]
            }
        end
    end

    return filtered, nil
end

return release_dates
