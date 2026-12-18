local monsters = {}

re.on_frame(function()
    monsters = {}

    local enemy_manager = sdk.get_managed_singleton("app.EnemyManager")

    if enemy_manager then
        local enemy_list = enemy_manager:get_field("_EnemyList")

        if enemy_list then
            local manage_infos = enemy_list:get_field("_Array")

            if manage_infos then
                local size = manage_infos:get_size()

                for i = 0, size - 1 do
                    local info = manage_infos:get_element(i)

                    if info then
                        local character_valid = info:call("get_CharacterValid()")
                        local context_valid = info:call("get_ContextValid()")

                        if character_valid and context_valid then
                            local holder = info:get_field("<Context>k__BackingField")

                            if holder then
                                local enemy_context = holder:get_field("_Em")
                                local character_context = holder:get_field("_Chara")

                                if enemy_context and character_context then
                                    -- large monsters only; remove this check to also list small ones
                                    if enemy_context:call("get_IsBoss()") then
                                        local health_manager =
                                            character_context:get_field("<HealthManager>k__BackingField")

                                        if health_manager then
                                            monsters[#monsters + 1] = {
                                                slot = i,
                                                id = enemy_context:call("get_EmID()"),
                                                health = health_manager:call("get_Health()"),
                                                max_health = health_manager:call("get_MaxHealth()"),
                                            }
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    imgui.begin_window("Health Viewer", true, 0)
    imgui.text("Monster Health:")

    if #monsters > 0 then
        for _, m in ipairs(monsters) do
            imgui.text(string.format("slot %d   Monster ID: %s", m.slot, tostring(m.id)))
            imgui.text(string.format("  Health: %s / %s", tostring(m.health), tostring(m.max_health)))
        end
    else
        imgui.text("No Target Found")
    end

    imgui.end_window()
end)