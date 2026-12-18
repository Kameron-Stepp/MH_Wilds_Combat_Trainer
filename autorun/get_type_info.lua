local TAG = "[TypeDumper] "

local state = {
    type_name = "app.cEnemyContext",
    singleton = "",            -- optional, e.g. "app.EnemyManager", to read live instance values
    include_parents = true,
    include_methods = true,
    include_fields = true,
    read_values = false,
    filter = "",
    result = nil,
    lines = nil,
    status = "",
}

local function q(f, ...)
    local ok, v = pcall(f, ...)
    if ok then return v end
    return nil
end

local function tname(td)
    return td and q(function() return td:get_full_name() end) or "?"
end

local function fmt_value(v)
    local t = type(v)
    if t == "nil" then return nil end
    if t == "boolean" or t == "string" then return v end
    if t == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return tostring(v) end
        return v
    end
    if t == "userdata" then
        if q(function() return sdk.is_managed_object(v) end) then
            local tn = q(function() return v:get_type_definition():get_full_name() end) or "?"
            local addr = q(function() return v:get_address() end)
            return string.format("<%s @0x%X>", tn, addr or 0)
        end
    end
    return tostring(v)
end

local STOP = { ["System.Object"] = true, ["via.clr.ManagedObject"] = true, ["System.ValueType"] = true }

local function dump_type(name)
    local td = sdk.find_type_definition(name)
    if not td then return nil, "type not found: " .. name end

    local obj = nil
    if state.read_values and state.singleton ~= "" then
        obj = q(function() return sdk.get_managed_singleton(state.singleton) end)
    end

    local out = {
        type = tname(td),
        singleton = state.singleton ~= "" and state.singleton or nil,
        instance_values = obj ~= nil,
        parents = {},
        methods = {},
        fields = {},
    }

    local cur, first = td, true
    while cur do
        local cn = tname(cur)
        if not first then
            if STOP[cn] then break end
            out.parents[#out.parents + 1] = cn
        end

        if state.include_methods then
            for _, m in ipairs(q(function() return cur:get_methods() end) or {}) do
                local params = {}
                local pts = q(function() return m:get_param_types() end)
                local pns = q(function() return m:get_param_names() end)
                for i, pt in ipairs(pts or {}) do
                    local s = tname(pt)
                    if pns and pns[i] then s = s .. " " .. tostring(pns[i]) end
                    params[i] = s
                end
                local rt = q(function() return m:get_return_type() end)
                local entry = {
                    name = q(function() return m:get_name() end) or "?",
                    declared_in = cn,
                    static = q(function() return m:is_static() end) == true,
                    returns = rt and tname(rt) or "void",
                    params = params,
                }
                entry.signature = string.format("%s%s %s(%s)",
                    entry.static and "static " or "", entry.returns, entry.name, table.concat(params, ", "))
                out.methods[#out.methods + 1] = entry
            end
        end

        if state.include_fields then
            for _, f in ipairs(q(function() return cur:get_fields() end) or {}) do
                local fname = q(function() return f:get_name() end) or "?"
                local ft = q(function() return f:get_type() end)
                local is_static = q(function() return f:is_static() end) == true
                local offset = q(function() return f:get_offset_from_base() end)
                local value = nil
                if state.read_values then
                    if is_static then
                        value = q(function() return f:get_data(nil) end)
                    elseif obj then
                        value = q(function() return obj:get_field(fname) end)
                    end
                end
                out.fields[#out.fields + 1] = {
                    name = fname,
                    declared_in = cn,
                    type = ft and tname(ft) or "?",
                    static = is_static,
                    offset = offset and string.format("0x%X", offset) or nil,
                    value = fmt_value(value),
                }
            end
        end

        first = false
        if not state.include_parents then break end
        cur = q(function() return cur:get_parent_type() end)
    end

    return out
end

local function field_line(f)
    local s = string.format("FIELD  %s%s : %s", f.static and "static " or "", f.name, f.type)
    if f.offset then s = s .. "  @" .. f.offset end
    if f.value ~= nil then s = s .. "  = " .. tostring(f.value) end
    return s .. "  [" .. f.declared_in .. "]"
end

local function method_line(m)
    return "METHOD " .. m.signature .. "  [" .. m.declared_in .. "]"
end

local function build_lines(r)
    local lines = { "TYPE " .. r.type }
    if #r.parents > 0 then lines[#lines + 1] = "PARENTS " .. table.concat(r.parents, " > ") end
    for _, f in ipairs(r.fields) do lines[#lines + 1] = field_line(f) end
    for _, m in ipairs(r.methods) do lines[#lines + 1] = method_line(m) end
    return lines
end

local function export_json(r)
    local fname = "TypeDump_" .. (r.type:gsub("[^%w_]", "_")) .. ".json"
    local ok, err = pcall(json.dump_file, fname, r)
    if ok then return fname end
    return nil, tostring(err)
end

re.on_draw_ui(function()
    if not imgui.tree_node("Type Dumper") then return end

    local ch, v
    ch, v = imgui.input_text("type name", state.type_name); if ch then state.type_name = v end
    ch, v = imgui.input_text("singleton (optional)", state.singleton); if ch then state.singleton = v end
    ch, v = imgui.checkbox("include parent types", state.include_parents); if ch then state.include_parents = v end
    ch, v = imgui.checkbox("methods", state.include_methods); if ch then state.include_methods = v end
    imgui.same_line()
    ch, v = imgui.checkbox("fields", state.include_fields); if ch then state.include_fields = v end
    imgui.same_line()
    ch, v = imgui.checkbox("read values", state.read_values); if ch then state.read_values = v end

    if imgui.button("Dump") then
        local name = state.type_name:match("^%s*(.-)%s*$")
        local ok, r, err = pcall(dump_type, name)
        if ok and r then
            state.result, state.lines = r, build_lines(r)
            state.status = string.format("%s: %d fields, %d methods%s", r.type, #r.fields, #r.methods,
                (state.read_values and state.singleton ~= "" and not r.instance_values) and "  (singleton not found)" or "")
        else
            state.result, state.lines = nil, nil
            state.status = "error: " .. tostring(ok and err or r)
        end
    end
    imgui.same_line()
    if imgui.button("Log to console") and state.lines then
        for _, line in ipairs(state.lines) do log.info(TAG .. line) end
        state.status = "logged " .. #state.lines .. " lines"
    end
    imgui.same_line()
    if imgui.button("Export JSON") and state.result then
        local f, err = export_json(state.result)
        state.status = f and ("saved reframework/data/" .. f) or ("export failed: " .. tostring(err))
    end

    imgui.text(state.status)

    if state.lines then
        ch, v = imgui.input_text("filter##td", state.filter); if ch then state.filter = v end
        imgui.begin_child_window("td_out", Vector2f.new(0, 320), true)
        local f = state.filter:lower()
        for _, line in ipairs(state.lines) do
            if f == "" or line:lower():find(f, 1, true) then imgui.text(line) end
        end
        imgui.end_child_window()
    end

    imgui.tree_pop()
end)