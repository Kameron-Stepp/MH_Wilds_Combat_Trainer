local T_Enemy  = sdk.find_type_definition("app.EnemyCharacter")
local T_EmDef  = sdk.find_type_definition("app.EnemyDef")
local fn_boss  = T_EmDef:get_method("isBossID(app.EnemyDef.ID)")
local fn_ename = T_EmDef:get_method("EnemyName(app.EnemyDef.ID)")
local fn_msg   = sdk.find_type_definition("via.gui.message"):get_method("get(System.Guid, via.Language)")

local function q(f, ...) local ok, v = pcall(f, ...) if ok then return v end end

local enabled, seen, cur, rows = false, {}, {}, {}
local name_cache, action_cache = {}, {}

sdk.hook(T_Enemy:get_method("update()"), function(args)
  if not enabled then return end
  local c = sdk.to_managed_object(args[2])
  if c then seen[c:get_address()] = c end
end, function(r) return r end)

local function em_name(id)
  if not name_cache[id] then
    name_cache[id] = q(function() return fn_msg:call(nil, fn_ename:call(nil, id), 1) end) or tostring(id)
  end
  return name_cache[id]
end

local function action_names(chara)
  local ext = q(function() return chara:call("get_Extend()"):call("get_Base()") end)
  local en = ext and q(function() return ext:get_type_definition():get_full_name() end)
  if not en then return {} end
  if action_cache[en] then return action_cache[en] end
  local tn = en:gsub("^app%.c", "app."):gsub("Extend$", "Action.ID")
  local td = sdk.find_type_definition(tn)
  local map = {}
  for _, f in ipairs(td and td:get_fields() or {}) do
    if f:is_static() then
      local v = q(function() return f:get_data(nil) end)
      if type(v) == "number" then map[v] = f:get_name() end
    end
  end
  action_cache[en] = map
  return map
end

re.on_frame(function()
  imgui.begin_window("Action logger", true, 0)
  local ch, v = imgui.checkbox("enabled", enabled); if ch then enabled = v end
  if imgui.button("save log") then json.dump_file("action_log.json", rows) end
  imgui.same_line()
  if imgui.button("clear") then rows, cur = {}, {} end
  local now = os.clock()
  for a, c in pairs(seen) do
    seen[a] = nil
    if q(function() return c:call("get_Valid()") end) == true then
      local ectx = q(function() return c:get_field("_Context"):call("get_Em()") end)
      local id = ectx and q(function() return ectx:call("get_EmID()") end)
      if id and q(function() return fn_boss:call(nil, id) end) then
        local aid = q(function() return c:call("get_BaseActionController()"):call("get_CurrentActionID()") end)
        local idx = aid and q(function() return aid:get_field("_Index") end)
        local layer = q(function() return c:call("get_MotionComponent()"):call("getLayer(System.UInt32)", 0) end)
        local f = layer and q(function() return layer:call("get_Frame()") end)
        local e = layer and q(function() return layer:call("get_EndFrame()") end)
        local k = cur[a]
        if idx and (not k or k.idx ~= idx) then
          if k then
            rows[#rows + 1] = { em = k.id, name = k.name, idx = k.idx, secs = now - k.t0, last_frame = k.f, end_frame = k.e }
          end
          k = { id = id, idx = idx, name = action_names(c)[idx] or "?", t0 = now, f = f, e = e }
          cur[a] = k
        elseif k then
          k.f, k.e = f, e
        end
        if k then
          imgui.text(string.format("%s  %d %s  frame %s / %s", em_name(id), k.idx, k.name, tostring(f), tostring(e)))
        end
      end
    end
  end
  imgui.end_window()
end)