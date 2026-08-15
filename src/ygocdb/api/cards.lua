--[[
    cards.lua - 全卡数据接口
    API: GET /api/v0/cards.zip
    API: GET /api/v0/cards.zip.md5
    功能: 一次性获取所有卡片信息（ZIP）及 MD5 校验值
--]]

local pkg = (...):match("^(.-%.api)%.")
local http = require(pkg .. ".http")

local cards = {}

--[[
    获取全卡数据的 MD5 校验值
    @return md5(string), error(string|nil)
--]]
function cards.get_md5()
    local data, err = http.get_text("/api/v0/cards.zip.md5")
    if not data then
        return nil, err
    end
    -- 去除可能的换行
    return data:match("^%s*(.-)%s*$"), nil
end

--[[
    检查全卡数据是否有更新
    @param local_md5  本地保存的 MD5 值
    @return has_update(boolean), remote_md5(string), error(string|nil)
--]]
function cards.check_update(local_md5)
    local remote_md5, err = cards.get_md5()
    if not remote_md5 then
        return false, nil, err
    end
    return remote_md5 ~= local_md5, remote_md5, nil
end

--[[
    下载全卡数据 ZIP 文件到本地
    @param file_path  保存路径（如 "cards.zip"）
    @return file_path(string), error(string|nil)
--]]
function cards.download_zip(file_path)
    return http.download("/api/v0/cards.zip", file_path)
end

return cards
