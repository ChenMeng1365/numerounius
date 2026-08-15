--[[
    test_api.lua - ygocdb API 全接口测试用例
    逐个调用每个 API 接口，验证返回结果

    运行方式:
        lua test/test_api.lua
--]]

-- 将控制台切换到 UTF-8，避免中文乱码
os.execute("chcp 65001 > nul")

package.path = "src/?.lua;src/?/init.lua;" .. package.path

-- io.output 默认编码可能仍是 GBK，强制设为 UTF-8
io.stdout:setvbuf("no")

local ygocdb = require("ygocdb.api")

local pass_count = 0
local fail_count = 0

local function section(title)
    print("\n" .. string.rep("=", 60))
    print("  " .. title)
    print(string.rep("=", 60))
end

local function check(name, ok, result, err)
    if ok and result ~= nil then
        pass_count = pass_count + 1
        print(("[PASS] %s"):format(name))
        return result
    else
        fail_count = fail_count + 1
        print(("[FAIL] %s: %s"):format(name, err or "no result"))
        return nil
    end
end

-- ==================== 1. 单卡查询 ====================
section("1. 单卡查询  card.get(16178681)")
do
    local info, err = ygocdb.card.get(16178681)
    if check("card.get", info ~= nil, info, err) then
        print(("  id=%s  name=%s  atk=%s"):format(
            info.id,
            info.text and info.text.name or "?",
            info.data and info.data.atk or "?"))
    end

    local full, err = ygocdb.card.get_full(89631139)
    if check("card.get_full", full ~= nil, full, err) then
        print(("  id=%s  name=%s"):format(full.id, full.text and full.text.name or "?"))
    end
end

-- ==================== 2. 卡片搜索 ====================
section("2. 卡片搜索  search.cards('青眼白龙')")
do
    local result, err = ygocdb.search.cards("青眼白龙")
    if check("search.cards", result ~= nil and result.result ~= nil, result, err) then
        print(("  匹配数量: %d"):format(#result.result))
        for i, card in ipairs(result.result) do
            if i <= 3 then
                print(("  [%d] %s  (id=%s, weight=%s)"):format(
                    i, card.cn_name, card.id, card.weight))
            end
        end
        print(("  下一页起始: %s"):format(result.next))
    end

    -- 自动分页搜索全部
    local all, err = ygocdb.search.all("青眼白龙")
    if check("search.all", all ~= nil, all, err) then
        print(("  全量匹配数量: %d"):format(#all))
    end
end

-- ==================== 3. 批量查询 ====================
section("3. 批量查询  cardset.query")
do
    -- 按密码批量
    local by_ids, err = ygocdb.cardset.by_ids({ 89631139, 78872731 })
    if check("cardset.by_ids", by_ids ~= nil, by_ids, err) then
        local card = by_ids["89631139"]
        if card and card.text then
            print(("  ids[89631139] name=%s"):format(card.text.name))
        end
    end

    -- 按 cid 批量
    local by_cids, err = ygocdb.cardset.by_cids({ 4007 })
    if check("cardset.by_cids", by_cids ~= nil, by_cids, err) then
        local card = by_cids["4007"]
        if card and card.text then
            print(("  cids[4007] name=%s"):format(card.text.name))
        end
    end

    -- 按名称批量
    local by_names, err = ygocdb.cardset.by_names({ "青眼白龙" })
    if check("cardset.by_names", by_names ~= nil, by_names, err) then
        local card = by_names["青眼白龙"]
        if card and card.text then
            print(("  names[青眼白龙] name=%s"):format(card.text.name))
        end
    end
end

-- ==================== 4. 全卡 MD5 校验 ====================
section("4. 全卡 MD5 校验  cards.get_md5()")
do
    local md5, err = ygocdb.cards.get_md5()
    if check("cards.get_md5", md5 ~= nil, md5, err) then
        print(("  MD5: %s"):format(md5))

        -- 测试更新检查
        local has_update, remote_md5, err = ygocdb.cards.check_update("00000000000000000000000000000000")
        if check("cards.check_update", has_update ~= nil, has_update, err) then
            print(("  与假MD5对比: need_update=%s"):format(tostring(has_update)))
        end
    end
end

-- ==================== 5. 发售日期 ====================
section("5. 发售日期  release_dates.get_all()")
do
    local all, err = ygocdb.release_dates.get_all()
    if check("release_dates.get_all", all ~= nil and #all > 0, all, err) then
        print(("  总卡片数: %d"):format(#all))
        local first = all[1]
        if first then
            print(("  首条: cid=%s id=%s"):format(first.cid, first.id))
            if first.release and first.release.jp then
                print(("  日文首发: %s (%s)"):format(
                    first.release.jp.date, first.release.jp.pack))
            end
        end
    end

    -- 按 cid 查询
    local info, err = ygocdb.release_dates.get_by_cid(4007)
    if check("release_dates.get_by_cid(4007)", info ~= nil, info, err) then
        if info.release and info.release.jp then
            print(("  cid=4007 日文: %s"):format(info.release.jp.date))
        end
        if info.release and info.release.sc then
            print(("  cid=4007 简中: %s"):format(info.release.sc.date))
        end
    end

    -- 按语种筛选
    local sc_list, err = ygocdb.release_dates.get_by_language("sc")
    if check("release_dates.get_by_language(sc)", sc_list ~= nil, sc_list, err) then
        print(("  简中发售卡片数: %d"):format(#sc_list))
    end
end

-- ==================== 6. 禁限卡表 ====================
section("6. 禁限卡表  limits.current()")
do
    local current, err = ygocdb.limits.current()
    if check("limits.current", current ~= nil, current, err) then
        -- 统计各语种禁限卡数量
        for _, lang in ipairs({ "jp", "en", "sc" }) do
            if current[lang] then
                local forbidden = current[lang].forbidden
                if forbidden and #forbidden > 0 then
                    print(("  %s 禁卡: %d 张"):format(lang, #forbidden))
                end
            end
        end
    end

    -- 含历史卡表
    local history, err = ygocdb.limits.history()
    if check("limits.history", history ~= nil, history, err) then
        if history.old then
            print("  历史卡表字段存在")
        end
    end
end

-- ==================== 7. 卡片 ID 变更记录 ====================
section("7. 卡片 ID 变更记录  changelog")
do
    -- JSON 格式
    local mapping, err = ygocdb.changelog.get_json()
    if check("changelog.get_json", mapping ~= nil, mapping, err) then
        local count = 0
        for k, v in pairs(mapping) do
            count = count + 1
            if count <= 3 then
                print(("  %s -> %s"):format(k, v))
            end
        end
        print(("  变更记录总数: %d"):format(count))
    end

    -- 数组格式
    local arr, err = ygocdb.changelog.get_array()
    if check("changelog.get_array", arr ~= nil, arr, err) then
        print("  数组格式获取成功")
    end

    -- 纯文本格式
    local text, err = ygocdb.changelog.get_text()
    if check("changelog.get_text", text ~= nil, text, err) then
        local lines = select(2, text:gsub("\n", "\n"))
        print(("  纯文本行数: %d"):format(lines + 1))
    end

    -- 查询单个 ID
    local first_old
    if mapping then
        for k, _ in pairs(mapping) do
            first_old = k
            break
        end
    end
    if first_old then
        local new_id, err = ygocdb.changelog.lookup(first_old)
        if check("changelog.lookup(" .. first_old .. ")", new_id ~= nil, new_id, err) then
            print(("  lookup(%s) = %s"):format(first_old, new_id))
        end
    end
end

-- ==================== 8. 卡图 CDN（纯本地，不发网络请求） ====================
section("8. 卡图 CDN  image")
do
    local url = ygocdb.image.ygopro_full(16178681)
    check("image.ygopro_full", url == "https://cdn.233.momobako.com/ygopro/pics/16178681.jpg", url)
    print("  " .. url)

    url = ygocdb.image.ygopro_thumb(16178681, "thumb")
    check("image.ygopro_thumb(thumb)", url == "https://cdn.233.momobako.com/ygopro/pics/16178681.jpg!thumb", url)
    print("  " .. url)

    url = ygocdb.image.jp(16178681)
    check("image.jp", url == "https://cdn.233.momobako.com/ygoimg/jp/16178681.webp", url)
    print("  " .. url)

    url = ygocdb.image.sc(16178681, "half")
    check("image.sc(half)", url == "https://cdn.233.momobako.com/ygoimg/sc/16178681.webp!half", url)
    print("  " .. url)

    url = ygocdb.image.en(89631139, "thumb2")
    check("image.en(thumb2)", url == "https://cdn.233.momobako.com/ygoimg/en/89631139.webp!thumb2", url)
    print("  " .. url)

    url = ygocdb.image.metadata_url("sc")
    check("image.metadata_url", url == "https://cdn.233.momobako.com/ygoimg/sc/metadata", url)
    print("  " .. url)
end

-- ==================== 汇总 ====================
section("测试汇总")
local total = pass_count + fail_count
print(("  通过: %d / %d"):format(pass_count, total))
print(("  失败: %d / %d"):format(fail_count, total))
if fail_count == 0 then
    print("  结果: 全部通过!")
else
    print("  结果: 存在失败项，请检查网络连接或 API 状态")
end

os.exit(fail_count == 0 and 0 or 1)
