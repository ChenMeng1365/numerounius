--[[
    decoder.lua - 步骤 1：位运算解码
    将 cards.json 中 data 字段的位运算编码解码为可读的结构化标签

    API:
        decoder.decode_card(card) -> decoded_card
        decoder.decode_all(cards) -> decoded_cards
--]]

local decoder = {}

-- ==================== type 位掩码定义 ====================

local TYPE_MAP = {
    [0x1]       = "怪兽",
    [0x2]       = "魔法",
    [0x4]       = "陷阱",
    [0x10]      = "通常",
    [0x20]      = "效果",
    [0x40]      = "融合",
    [0x80]      = "仪式",
    [0x100]     = "陷阱怪兽",
    [0x200]     = "灵魂",
    [0x400]     = "同盟",
    [0x800]     = "二重",
    [0x1000]    = "调整",
    [0x2000]    = "同调",
    [0x4000]    = "超量",
    [0x1000000] = "灵摆",
    [0x2000000] = "连接",
}

-- ==================== attribute 定义 ====================

local ATTR_MAP = {
    [0x01] = "地",
    [0x02] = "水",
    [0x04] = "炎",
    [0x08] = "风",
    [0x10] = "光",
    [0x20] = "暗",
    [0x40] = "神",
}

-- ==================== race 位掩码定义 ====================

local RACE_MAP = {
    [0x1]    = "战士族",
    [0x2]    = "魔法师",
    [0x4]    = "天使族",
    [0x8]    = "恶魔族",
    [0x10]   = "不死族",
    [0x20]   = "机械族",
    [0x40]   = "水族",
    [0x80]   = "炎族",
    [0x100]  = "岩石族",
    [0x200]  = "鸟兽族",
    [0x400]  = "植物族",
    [0x800]  = "龙族",
    [0x1000] = "兽族",
    [0x2000] = "兽战士族",
    [0x4000] = "恐龙族",
    [0x8000] = "鱼族",
    [0x10000] = "海龙族",
    [0x20000] = "爬虫类族",
    [0x40000] = "幻龙族",
    [0x80000] = "电子界族",
    [0x100000] = "幻神兽族",
    [0x200000] = "创造神族",
}

-- ==================== level 复合编码解析 ====================

local function parse_level(level)
    if not level then return nil end
    local star = level & 0xff
    local is_rank = (star == 0xff)
    if is_rank then star = 0 end
    local left_scale = (level >> 16) & 0xff
    local right_scale = (level >> 24) & 0xff
    local is_pendulum = (left_scale ~= 0 or right_scale ~= 0)
    return {
        star = is_rank and 0 or star,
        is_rank = is_rank,
        left_scale = left_scale,
        right_scale = right_scale,
        is_pendulum = is_pendulum,
    }
end

-- ==================== setcode 解析 ====================

local function parse_setcode(setcode)
    if not setcode or setcode == 0 then return {} end
    local archetypes = {}
    -- 每 16 位一个系列，最多 4 个
    for i = 0, 3 do
        local code = (setcode >> (i * 16)) & 0xffff
        if code ~= 0 then
            archetypes[#archetypes + 1] = code
        end
    end
    return archetypes
end

-- ==================== 位掩码解码 ====================

local function decode_bitmask(value, map)
    local result = {}
    for bit, name in pairs(map) do
        if value & bit ~= 0 then
            result[#result + 1] = name
        end
    end
    return result
end

-- ==================== 解码单张卡片 ====================

function decoder.decode_card(card)
    local data = card.data or {}
    local decoded = {}

    -- 保留原始字段
    for k, v in pairs(card) do
        decoded[k] = v
    end

    -- 解码 type
    decoded.card_type = decode_bitmask(data.type or 0, TYPE_MAP)

    -- 解码 attribute
    local attr = data.attribute
    if attr and ATTR_MAP[attr] then
        decoded.attr_name = ATTR_MAP[attr]
    end

    -- 解码 level
    decoded.level_info = parse_level(data.level)

    -- 解码 race
    local races = decode_bitmask(data.race or 0, RACE_MAP)
    decoded.race_names = races

    -- 解码 setcode
    decoded.archetype_codes = parse_setcode(data.setcode)

    -- atk/def 特殊值处理
    decoded.atk_display = data.atk
    if data.atk == -2 then decoded.atk_display = "?"
    elseif data.atk == -1 then decoded.atk_display = "?"
    end

    decoded.def_display = data.def
    if data.def == -2 then decoded.def_display = "?"
    elseif data.def == -1 then decoded.def_display = "?"
    end

    return decoded
end

-- ==================== 解码全部卡片 ====================

function decoder.decode_all(cards)
    local decoded = {}
    for cid, card in pairs(cards) do
        decoded[cid] = decoder.decode_card(card)
    end
    return decoded
end

return decoder
