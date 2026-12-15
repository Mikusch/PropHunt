#pragma semicolon 1
#pragma newdecls required

static bool g_IsRevealed[MAXPLAYERS + 1];
static bool g_IsSwitchingTeams[MAXPLAYERS + 1];
static int g_PropsAtRoundStart;

void Events_Init()
{
	PSM_AddEventHook("player_spawn", OnGameEvent_player_spawn);
	PSM_AddEventHook("player_death", OnGameEvent_player_death);
	PSM_AddEventHook("player_team", OnGameEvent_player_team);
	PSM_AddEventHook("post_inventory_application", OnGameEvent_post_inventory_application);
	PSM_AddEventHook("teamplay_round_start", OnGameEvent_teamplay_round_start);
	PSM_AddEventHook("teamplay_round_win", OnGameEvent_teamplay_round_win);
	PSM_AddEventHook("arena_round_start", OnGameEvent_arena_round_start);
}

static void OnGameEvent_player_spawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));

	g_IsSwitchingTeams[client] = false;
	PHPlayer(client).TogglePropLock(false, false);
	PHPlayer(client).ResetAutoTauntTime();
	ClearPropReveal(client);
	
	TFTeam team = TF2_GetClientTeam(client);

	if (team == TFTeam_Props)
		AcceptEntityInput(client, "DisableShadow");

	SetEntityGravity(client, ph_gravity_modifier.FloatValue);
}

static void OnGameEvent_player_death(Event event, const char[] name, bool dontBroadcast)
{
	int victim = GetClientOfUserId(event.GetInt("userid"));
	int attacker = GetClientOfUserId(event.GetInt("attacker"));
	int assister = GetClientOfUserId(event.GetInt("assister"));
	
	if (victim != attacker && IsEntityClient(attacker) && IsClientInGame(attacker) && IsPlayerAlive(attacker))
	{
		// Nerf health reward for props
		int healthToAdd;
		if (TF2_GetClientTeam(attacker) == TFTeam_Props)
			healthToAdd = Min(PHPlayer(victim).GetMaxHealth() / 2, ph_prop_max_health.IntValue - GetEntityHealth(attacker));
		else
			healthToAdd = PHPlayer(victim).GetMaxHealth();
		
		if (healthToAdd > 0)
		{
			AddEntityHealth(attacker, healthToAdd);
			
			// The assister gets a bit of health as well
			if (IsEntityClient(assister) && IsClientInGame(assister) && IsPlayerAlive(assister))
				AddEntityHealth(assister, healthToAdd / 2);
		}
	}
	
	// The player can be off flying the camera, but the locked prop is where the body is
	if (TF2_GetClientTeam(victim) == TFTeam_Props && !g_IsSwitchingTeams[victim])
		DispatchPropBreakEffect(PHPlayer(victim).LockedProp.IsValid() ? PHPlayer(victim).LockedProp.index : victim);
	
	PHPlayer(victim).TogglePropLock(false, false);
	
	if (TF2_GetClientTeam(victim) == TFTeam_Props)
		HidePropControls(victim);
	
	if (!g_IsSwitchingTeams[victim])
		CheckLastPropStanding(victim);
	
	g_IsSwitchingTeams[victim] = false;
}

static void OnGameEvent_player_team(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client == 0)
		return;

	PHPlayer(client).TogglePropLock(false, false);

	if (event.GetBool("disconnect"))
		return;

	// The event fires before the team changes
	TFTeam team = view_as<TFTeam>(event.GetInt("team"));
	TFTeam oldTeam = view_as<TFTeam>(event.GetInt("oldteam"));

	if (IsPlayerAlive(client))
	{
		CheckLastPropStanding(client);
		g_IsSwitchingTeams[client] = true;
	}

	if (team == TFTeam_Props || (g_InSetup && oldTeam == TFTeam_Spectator))
		PHPlayer(client).CanSpawnInSetup = false;

	if (oldTeam == TFTeam_Props)
		HidePropControls(client);

	int entity = -1;
	while ((entity = FindEntityByClassname(entity, "base_boss")) != -1)
	{
		if (IsLockedProp(entity) || IsDecoy(entity))
			CFakeProp(entity).UpdateCollisionGroup(client, team);

		if (IsLockedProp(entity))
			CFakeProp(entity).UpdateTransmit(client, team);
	}
}

static void OnGameEvent_post_inventory_application(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client == 0)
		return;

	if (TF2_GetClientTeam(client) == TFTeam_Props)
	{
		// Fixes an exploit where you could keep your hunter weapons as a prop
		TF2_RemoveAllWeapons(client);
	}
	else if (TF2_GetClientTeam(client) == TFTeam_Hunters && ph_hunter_grapplinghook_enabled.BoolValue)
	{
		Handle item = TF2Items_CreateItem(PRESERVE_ATTRIBUTES);
		
		char classname[64];
		TF2Econ_GetItemClassName(ITEM_DEFINDEX_GRAPPLINGHOOK, classname, sizeof(classname));
		
		TF2Items_SetClassname(item, classname);
		TF2Items_SetItemIndex(item, ITEM_DEFINDEX_GRAPPLINGHOOK);
		TF2Items_SetLevel(item, 1);
		
		int grapplingHook = TF2Items_GiveNamedItem(client, item);
		
		delete item;
		
		SetEntProp(grapplingHook, Prop_Send, "m_bValidatedAttachedEntity", true);
		EquipPlayerWeapon(client, grapplingHook);
	}
}

static void OnGameEvent_teamplay_round_start(Event event, const char[] name, bool dontBroadcast)
{
	g_InSetup = false;
	g_IsLastPropStanding = false;
	g_SetupSpawnBlockedAccounts.Clear();
	
	delete g_ControlPointBonusTimer;
	
	// Start a truce to avoid murder before the round even started
	GameRules_SetProp("m_bTruceActive", ph_setup_truce.BoolValue);
	
	for (int client = 1; client <= MaxClients; client++)
	{
		PHPlayer(client).Reset();
		
		if (IsClientInGame(client) && TF2_GetClientTeam(client) == TFTeam_Props)
		{
			SetVariantInt(PHPlayer(client).InForcedTauntCam);
			AcceptEntityInput(client, "SetForcedTauntCam");
		}
	}
}

static void OnGameEvent_teamplay_round_win(Event event, const char[] name, bool dontBroadcast)
{
	g_InSetup = false;
	
	int timer = EntRefToEntIndex(g_RoundTimer);
	if (timer != -1)
		AcceptEntityInput(timer, "Pause");
	
	delete g_ControlPointBonusTimer;
	SDKHooks_SetControlPointGlowsEnabled(false);
	
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;
		
		if (TF2_GetClientTeam(client) == TFTeam_Props && IsPlayerAlive(client))
		{
			PHPlayer(client).TogglePropLock(false, false);
			RevealProp(client);
		}
	}
	
	// Always switch teams on round end
	SDKCall_CTeamplayRules_SetSwitchTeams(true);
}

static void OnGameEvent_arena_round_start(Event event, const char[] name, bool dontBroadcast)
{
	g_InSetup = true;
	g_PropsAtRoundStart = 0;
	
	int timer = CreateEntityByName("team_round_timer");
	if (timer != -1)
	{
		DispatchKeyValue(timer, "show_in_hud", "1");
		SetEntProp(timer, Prop_Data, "m_nSetupTimeLength", ph_setup_time.IntValue);
		SetEntProp(timer, Prop_Data, "m_nTimerInitialLength", ph_round_time.IntValue);
		SetEntProp(timer, Prop_Data, "m_nTimerMaxLength", ph_round_time.IntValue);
		
		if (DispatchSpawn(timer))
		{
			g_RoundTimer = EntIndexToEntRef(timer);
			AcceptEntityInput(timer, "Enable");
			
			PSM_HookSingleEntityOutput(timer, "OnSetupFinished", EntityOutput_OnSetupFinished, true);
			PSM_HookSingleEntityOutput(timer, "OnFinished", EntityOutput_OnFinished, true);
		}
	}
	
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;
		
		TFTeam team = TF2_GetClientTeam(client);
		
		if (team == TFTeam_Props)
		{
			PHPlayer(client).CanSpawnInSetup = false;
			
			if (IsPlayerAlive(client))
				g_PropsAtRoundStart++;
		}
		else if (team == TFTeam_Hunters && ph_hunter_setup_freeze.BoolValue)
		{
			TF2Attrib_AddCustomPlayerAttribute(client, "no_attack", 1.0);
		}
	}
}

static void RevealProp(int prop)
{
	g_IsRevealed[prop] = true;
	SetEntProp(prop, Prop_Send, "m_bGlowEnabled", true);

	Event annotation = CreateEvent("show_annotation");
	if (!annotation)
		return;

	char model[PLATFORM_MAX_PATH];
	PHPlayer(prop).GetEffectiveModelName(model, sizeof(model));
	GetModelTidyName(model, model, sizeof(model));

	float origin[3], maxs[3];
	GetClientAbsOrigin(prop, origin);
	GetClientMaxs(prop, maxs);
	origin[2] += maxs[2];

	annotation.SetInt("id", prop);
	annotation.SetFloat("worldPosX", origin[0]);
	annotation.SetFloat("worldPosY", origin[1]);
	annotation.SetFloat("worldPosZ", origin[2]);
	annotation.SetFloat("lifetime", mp_bonusroundtime.FloatValue);
	annotation.SetBool("show_effect", true);

	for (int client = 1; client <= MaxClients; client++)
	{
		if (client == prop || !IsClientInGame(client) || IsFakeClient(client))
			continue;

		char text[256];
		Format(text, sizeof(text), "%T", "PH_Prop_Reveal_Annotation", client, prop, model);

		annotation.SetString("text", text);
		annotation.FireToClient(client);
	}

	annotation.Cancel();
}

void ClearPropReveal(int client)
{
	if (!g_IsRevealed[client])
		return;

	g_IsRevealed[client] = false;
	SetEntProp(client, Prop_Send, "m_bGlowEnabled", false);
}

static Action Timer_RefreshControlPointBonus(Handle timer)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		PHPlayer(client).HasReceivedBonus = false;
	}
	
	SDKHooks_ShowControlPointGlowsToAll();
	CPrintToChatAll("%s %t", PLUGIN_TAG, "PH_Bonus_Refreshed");
	
	return Plugin_Continue;
}

static Action EntityOutput_OnSetupFinished(const char[] output, int caller, int activator, float delay)
{
	g_InSetup = false;
	
	delete g_ControlPointBonusTimer;
	g_ControlPointBonusTimer = CreateTimer(ph_bonus_refresh_interval.FloatValue, Timer_RefreshControlPointBonus, _, TIMER_REPEAT);
	TriggerTimer(g_ControlPointBonusTimer);
	
	if (IsSeekingTime())
		SDKHooks_SetControlPointGlowsEnabled(true);
	
	RequestFrame(RequestFrameCallback_CheckLastPropAfterSetup);
	
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;
		
		PHPlayer(client).ResetAutoTauntTime();
		
		if (TF2_GetClientTeam(client) != TFTeam_Hunters)
			continue;
		
		TF2Attrib_RemoveCustomPlayerAttribute(client, "no_attack");
	}
	
	char relayName[64];
	ph_relay_name.GetString(relayName, sizeof(relayName));
	
	if (relayName[0])
	{
		int relay = -1;
		while ((relay = FindEntityByClassname(relay, "logic_relay")) != -1)
		{
			char name[64];
			GetEntPropString(relay, Prop_Data, "m_iName", name, sizeof(name));
			
			if (StrEqual(name, relayName))
				AcceptEntityInput(relay, "Trigger");
		}
	}
	
	if (ph_open_doors_after_setup.BoolValue)
	{
		int door = -1;
		while ((door = FindEntityByClassname(door, "func_door")) != -1)
		{
			AcceptEntityInput(door, "Open");
		}
	}
	
	GameRules_SetProp("m_bTruceActive", false);
	
	return Plugin_Continue;
}

static Action EntityOutput_OnFinished(const char[] output, int caller, int activator, float delay)
{
	SetWinningTeam(TFTeam_Props);
	
	return Plugin_Continue;
}

static void RequestFrameCallback_CheckLastPropAfterSetup()
{
	if (!PSM_IsEnabled() || g_IsLastPropStanding || !IsSeekingTime())
		return;
	
	if (g_PropsAtRoundStart > 1 && GetAlivePropCount() == 1)
		StartLastPropStanding();
}
