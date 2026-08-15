--[[
    cardset.lua - 批量查询接口
    API: POST /api/v0/cardset
    功能: 批量获取多张卡片信息，可按密码 / cid / 名称查询
--]]

local pkg = (...):match("^(.-%.api)%.")
local http = require(pkg .. ".http")
local json = require(pkg .. ".json")

local cardset = {}

--[[
    批量查询卡片信息
    @param opts  查询参数 table:
                    ids    - 卡片密码数组 (number[])
                    cids   - cid 数组 (number[])
                    names  - 卡片名称字符串数组 (string[])
    @return result(table), error(string|nil)
        result 以请求中的 id/cid/名称为键，对应卡片信息为值
--]]
function cardset.query(opts)
    opts = opts or {}

    local body = {}
    if opts.ids and #opts.ids > 0 then
        body.ids = opts.ids
    end
    if opts.cids and #opts.cids > 0 then
        body.cids = opts.cids
    end
    if opts.names and #opts.names > 0 then
        body.names = opts.names
    end

    if not next(body) then
        return nil, "at least one of ids/cids/names must be provided"
    end

    -- 检查条数限制
    local total = 0
    if body.ids then total = total + #body.ids end
    if body.cids then total = total + #body.cids end
    if body.names then total = total + #body.names end
    if total > 100 then
        return nil, "total query count exceeds 100 limit"
    end

    local json_body = json.encode(body)

    local data, err = http.post("/api/v0/cardset", json_body, {
        ["Content-Type"] = "application/json"
    })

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
    按密码批量查询
    @param ids  卡片密码数组
    @return result(table), error(string|nil)
--]]
function cardset.by_ids(ids)
    return cardset.query({ ids = ids })
end

--[[
    按 cid 批量查询
    @param cids  cid 数组
    @return result(table), error(string|nil)
--]]
function cardset.by_cids(cids)
    return cardset.query({ cids = cids })
end

--[[
    按卡名批量查询
    @param names  卡片名称数组
    @return result(table), error(string|nil)
--]]
function cardset.by_names(names)
    return cardset.query({ names = names })
end

return cardset
