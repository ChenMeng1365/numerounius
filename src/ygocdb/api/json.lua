--[[
    json.lua - 纯 Lua JSON 编解码模块
    不依赖任何第三方库，支持 table / string / number / boolean / null
--]]

local json = {}

-- ==================== 编码 ====================

local function encode_string(s)
    local replacements = {
        ['"'] = '\\"',
        ['\\'] = '\\\\',
        ['/'] = '\\/',
        ['\b'] = '\\b',
        ['\f'] = '\\f',
        ['\n'] = '\\n',
        ['\r'] = '\\r',
        ['\t'] = '\\t',
    }
    s = s:gsub('[%z%c\\"/]', function(c)
        return replacements[c] or string.format("\\u%04x", c:byte())
    end)
    return '"' .. s .. '"'
end

local function encode_value(v)
    local tv = type(v)
    if tv == "nil" then
        return "null"
    elseif tv == "boolean" then
        return v and "true" or "false"
    elseif tv == "number" then
        if v ~= v or v == math.huge or v == -math.huge then
            return "null"
        end
        if v == math.floor(v) and math.abs(v) < 1e15 then
            return tostring(math.floor(v))
        end
        return tostring(v)
    elseif tv == "string" then
        return encode_string(v)
    elseif tv == "table" then
        -- 判断是数组还是对象
        local is_array = true
        local count = 0
        for k, _ in pairs(v) do
            count = count + 1
            if type(k) ~= "number" or k ~= math.floor(k) or k < 1 then
                is_array = false
                break
            end
        end
        if is_array and count > 0 then
            local parts = {}
            for i = 1, count do
                parts[i] = encode_value(v[i])
            end
            return "[" .. table.concat(parts, ",") .. "]"
        elseif count == 0 then
            return "[]"
        else
            local parts = {}
            for k, val in pairs(v) do
                parts[#parts + 1] = encode_string(tostring(k)) .. ":" .. encode_value(val)
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

function json.encode(v)
    return encode_value(v)
end

-- ==================== 解码 ====================

local decode_pos

local function decode_error(msg)
    error("JSON parse error at pos " .. decode_pos .. ": " .. msg, 2)
end

local function peek(str)
    return str:sub(decode_pos, decode_pos)
end

local function consume(str, expected)
    local actual = str:sub(decode_pos, decode_pos + #expected - 1)
    if actual ~= expected then
        decode_error("expected '" .. expected .. "', got '" .. actual .. "'")
    end
    decode_pos = decode_pos + #expected
end

local function skip_whitespace(str)
    while decode_pos <= #str do
        local c = str:sub(decode_pos, decode_pos)
        if c == " " or c == "\t" or c == "\n" or c == "\r" then
            decode_pos = decode_pos + 1
        else
            break
        end
    end
end

local function decode_string(str)
    consume(str, '"')
    local result = {}
    while decode_pos <= #str do
        local c = str:sub(decode_pos, decode_pos)
        if c == '"' then
            decode_pos = decode_pos + 1
            return table.concat(result)
        elseif c == "\\" then
            decode_pos = decode_pos + 1
            local esc = str:sub(decode_pos, decode_pos)
            if esc == "u" then
                local hex = str:sub(decode_pos + 1, decode_pos + 4)
                decode_pos = decode_pos + 5
                local code = tonumber(hex, 16)
                if not code then decode_error("invalid unicode escape") end
                if code >= 0xD800 and code <= 0xDBFF then
                    -- UTF-16 surrogate pair
                    local hex2 = str:sub(decode_pos + 2, decode_pos + 5)
                    decode_pos = decode_pos + 6
                    local code2 = tonumber(hex2, 16)
                    if not code2 then decode_error("invalid surrogate pair") end
                    code = 0x10000 + ((code - 0xD800) * 0x400) + (code2 - 0xDC00)
                end
                result[#result + 1] = utf8 and utf8.char(code) or string.char(code % 256)
            else
                local esc_map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", ['"'] = '"', ["\\"] = "\\", ["/"] = "/" }
                result[#result + 1] = esc_map[esc] or esc
                decode_pos = decode_pos + 1
            end
        else
            result[#result + 1] = c
            decode_pos = decode_pos + 1
        end
    end
    decode_error("unterminated string")
end

local function decode_number(str)
    local start = decode_pos
    if peek(str) == "-" then decode_pos = decode_pos + 1 end
    while decode_pos <= #str do
        local c = str:sub(decode_pos, decode_pos)
        if c:match("[%d%.eE%+%-%.]") then
            decode_pos = decode_pos + 1
        else
            break
        end
    end
    local num_str = str:sub(start, decode_pos - 1)
    local num = tonumber(num_str)
    if not num then decode_error("invalid number: " .. num_str) end
    return num
end

local function decode_value(str)
    skip_whitespace(str)
    local c = peek(str)
    if c == '"' then
        return decode_string(str)
    elseif c == "{" then
        decode_pos = decode_pos + 1
        local obj = {}
        skip_whitespace(str)
        if peek(str) == "}" then
            decode_pos = decode_pos + 1
            return obj
        end
        while true do
            skip_whitespace(str)
            local key = decode_string(str)
            skip_whitespace(str)
            consume(str, ":")
            obj[key] = decode_value(str)
            skip_whitespace(str)
            local sep = peek(str)
            if sep == "," then
                decode_pos = decode_pos + 1
            elseif sep == "}" then
                decode_pos = decode_pos + 1
                break
            else
                decode_error("expected ',' or '}'")
            end
        end
        return obj
    elseif c == "[" then
        decode_pos = decode_pos + 1
        local arr = {}
        skip_whitespace(str)
        if peek(str) == "]" then
            decode_pos = decode_pos + 1
            return arr
        end
        local idx = 1
        while true do
            arr[idx] = decode_value(str)
            idx = idx + 1
            skip_whitespace(str)
            local sep = peek(str)
            if sep == "," then
                decode_pos = decode_pos + 1
            elseif sep == "]" then
                decode_pos = decode_pos + 1
                break
            else
                decode_error("expected ',' or ']'")
            end
        end
        return arr
    elseif c == "t" then
        consume(str, "true")
        return true
    elseif c == "f" then
        consume(str, "false")
        return false
    elseif c == "n" then
        consume(str, "null")
        return nil
    elseif c == "-" or c:match("%d") then
        return decode_number(str)
    else
        decode_error("unexpected character: " .. c)
    end
end

function json.decode(str)
    decode_pos = 1
    local result = decode_value(str)
    skip_whitespace(str)
    if decode_pos <= #str then
        decode_error("trailing data")
    end
    return result
end

return json
