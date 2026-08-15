--[[
    init.lua - ygocdb API 模块入口
    统一导出所有 API 接口模块

    使用方式:
        local ygocdb = require("ygocdb.api")
        local card = ygocdb.card.get(16178681)
        local results = ygocdb.search.cards("青眼白龙")
--]]

local pkg = (...)

return {
    http           = require(pkg .. ".http"),
    json           = require(pkg .. ".json"),
    card           = require(pkg .. ".card"),
    cards          = require(pkg .. ".cards"),
    search         = require(pkg .. ".search"),
    cardset        = require(pkg .. ".cardset"),
    release_dates  = require(pkg .. ".release_dates"),
    limits         = require(pkg .. ".limits"),
    changelog      = require(pkg .. ".changelog"),
    image          = require(pkg .. ".image"),
}
