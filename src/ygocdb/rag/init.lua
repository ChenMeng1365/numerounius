--[[
    init.lua - ygocdb RAG 模块入口
    统一导出所有 RAG 子模块

    使用方式:
        local rag = require("ygocdb.rag")
        local decoded = rag.decoder.decode_card(card_data)
        local results = rag.retriever.search("暗属性同调怪兽无效效果", {top_k = 10})
        local answer = rag.reasoner.ask("灰流丽能否连锁融合")
--]]

local pkg = (...)

return {
    -- 步骤 1-3：数据预处理
    decoder         = require(pkg .. ".decoder"),
    clause_splitter = require(pkg .. ".clause_splitter"),
    graph_builder   = require(pkg .. ".graph_builder"),

    -- 步骤 5-6：检索引擎
    bm25_search     = require(pkg .. ".bm25_search"),
    vector_search   = require(pkg .. ".vector_search"),
    graph_search    = require(pkg .. ".graph_search"),
    retriever       = require(pkg .. ".retriever"),

    -- 步骤 7-8：推理层
    prompt_builder  = require(pkg .. ".prompt_builder"),
    reasoner        = require(pkg .. ".reasoner"),
}
