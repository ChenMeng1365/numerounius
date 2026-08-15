--[[
    image.lua - 卡图 CDN 辅助接口
    非 API 接口，用于构建卡图 URL
    CDN: cdn.233.momobako.com
--]]

local image = {}

local CDN_BASE = "https://cdn.233.momobako.com"

-- 卡图目录路径
image.PATHS = {
    ygopro_pics = "/ygopro/pics",  -- JPEG 格式
    jp           = "/ygoimg/jp",   -- WebP 格式
    en           = "/ygoimg/en",   -- WebP 格式
    sc           = "/ygoimg/sc",   -- WebP 格式
    ygopro       = "/ygoimg/ygopro" -- WebP 格式
}

-- 缩略图参数
image.SIZE_PARAMS = {
    half   = "!half",    -- 200x290
    thumb2 = "!thumb2",  -- 82x120
    thumb  = "!thumb",   -- 44x64
    art    = "!art",     -- 256x256 (仅 /ygopro/pics)
    artp   = "!artp",    -- 290x216 (仅 /ygopro/pics，灵摆卡)
}

--[[
    构建卡图 URL
    @param card_id   卡片密码 (number 或 string)
    @param source    卡图来源 ("ygopro_pics", "jp", "en", "sc", "ygopro")
                       默认 "ygopro_pics"
    @param size      缩略图尺寸 ("half", "thumb2", "thumb", "art", "artp")
                       nil 表示原图
    @return url(string)
--]]
function image.url(card_id, source, size)
    source = source or "ygopro_pics"
    local path = image.PATHS[source]
    if not path then
        error("invalid source: " .. tostring(source) .. ", valid: ygopro_pics, jp, en, sc, ygopro")
    end

    -- /ygopro/pics 使用 .jpg，其余使用 .webp
    local ext = (source == "ygopro_pics") and ".jpg" or ".webp"
    local url = CDN_BASE .. path .. "/" .. tostring(card_id) .. ext

    if size then
        local param = image.SIZE_PARAMS[size]
        if not param then
            error("invalid size: " .. tostring(size) .. ", valid: half, thumb2, thumb, art, artp")
        end
        url = url .. param
    end

    return url
end

--[[
    获取 YGOPro 卡图原图 URL
    @param card_id  卡片密码
    @return url(string)
--]]
function image.ygopro_full(card_id)
    return image.url(card_id, "ygopro_pics", nil)
end

--[[
    获取 YGOPro 卡图缩略图 URL
    @param card_id   卡片密码
    @param size      "half" | "thumb2" | "thumb" | "art" | "artp"
    @return url(string)
--]]
function image.ygopro_thumb(card_id, size)
    return image.url(card_id, "ygopro_pics", size)
end

--[[
    获取日文版卡图 URL
    @param card_id   卡片密码
    @param size      可选缩略图尺寸
    @return url(string)
--]]
function image.jp(card_id, size)
    return image.url(card_id, "jp", size)
end

--[[
    获取英文版卡图 URL
    @param card_id   卡片密码
    @param size      可选缩略图尺寸
    @return url(string)
--]]
function image.en(card_id, size)
    return image.url(card_id, "en", size)
end

--[[
    获取简体中文版卡图 URL
    @param card_id   卡片密码
    @param size      可选缩略图尺寸
    @return url(string)
--]]
function image.sc(card_id, size)
    return image.url(card_id, "sc", size)
end

--[[
    获取指定卡图目录的 metadata 文件 URL
    @param source  卡图来源 ("jp", "en", "sc", "ygopro")
    @return url(string)
--]]
function image.metadata_url(source)
    source = source or "sc"
    local path = image.PATHS[source]
    if not path then
        error("invalid source: " .. tostring(source))
    end
    return CDN_BASE .. path .. "/metadata"
end

return image
