/*
 * Copyright (C) 2025  Mikusch
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

#pragma semicolon 1
#pragma newdecls required

static bool g_IsRevealed[MAXPLAYERS + 1];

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

	PHPlayer(client).TogglePropLock(false, false);
	ClearPropReveal(client);
	
	TFTeam team = TF2_GetClientTeam(client);

	if (team == TFTeam_Props)
	{
		TF2_SetPlayerClass(client, TFClass_Scout, _, false);
		AcceptEntityInput(client, "DisableShadow");

		// Changing the class keeps the health of the class the player spawned as
		SetEntityHealth(client, SDKCall_CBaseEntity_GetMaxHealth(client));

		// Some things, like setting conditions, only works with a delay
		PSM_CreateTimer(0.1, Timer_PropPostSpawn, GetClientSerial(client));
	}

	// Prevent Spy from using TargetID to find props
	if (team == TFTeam_Hunters && TF2_GetPlayerClass(client) == TFClass_Spy)
		SetEntProp(client, Prop_Send, "m_iHideHUD", GetEntProp(client, Prop_Send, "m_iHideHUD") | HIDEHUD_TARGET_ID);
	else
		SetEntProp(client, Prop_Send, "m_iHideHUD", GetEntProp(client, Prop_Send, "m_iHideHUD") & ~HIDEHUD_TARGET_ID);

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
			healthToAdd = Min(GetPlayerMaxHealth(victim) / 2, ph_prop_max_health.IntValue - GetEntityHealth(attacker));
		else
			healthToAdd = GetPlayerMaxHealth(victim);
		
		if (healthToAdd > 0)
		{
			// Give the attacker some health back
			AddEntityHealth(attacker, healthToAdd);
			
			// The assister gets a bit of health as well
			if (IsEntityClient(assister) && IsClientInGame(assister) && IsPlayerAlive(assister))
				AddEntityHealth(assister, healthToAdd / 2);
		}
	}
	
	PHPlayer(victim).TogglePropLock(false, false);
	CheckLastPropStanding(victim);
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

	int entity = -1;
	while ((entity = FindEntityByClassname(entity, "base_boss")) != -1)
	{
		if (IsFakeProp(entity) || IsDecoy(entity))
			CFakeProp(entity).UpdateCollisionGroup(client, team);
	}
}

static void OnGameEvent_post_inventory_application(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client == 0)
		return;

	if (TF2_GetClientTeam(client) == TFTeam_Props && !PHPlayer(client).IsLastProp)
	{
		// Fixes an exploit where you could keep your hunter weapons as a prop
		TF2_RemoveAllWeapons(client);
	}
	else if (TF2_GetClientTeam(client) == TFTeam_Hunters)
	{
		// Quick and dirty way to restore alpha values from previous round
		for (int slot = 0; slot <= 5; slot++)
		{
			int weapon = GetPlayerWeaponSlot(client, slot);
			if (weapon != -1)
				SetItemAlpha(weapon, 255);
		}
		
		// Generate a Grappling Hook for the Hunters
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
	
	KillControlPointBonusTimer();
	
	// Start a truce to avoid murder before the round even started
	GameRules_SetProp("m_bTruceActive", ph_setup_truce.BoolValue);
	
	for (int client = 1; client <= MaxClients; client++)
	{
		PHPlayer(client).Reset();
	}
}

static void OnGameEvent_teamplay_round_win(Event event, const char[] name, bool dontBroadcast)
{
	KillControlPointBonusTimer();
	SDKHooks_SetControlPointGlowsEnabled(false);
	
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;
		
		// Reset this so no prop spawns with guns next round
		PHPlayer(client).IsLastProp = false;
		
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
	
	// Create the setup and round timer
	int timer = CreateEntityByName("team_round_timer");
	if (timer != -1)
	{
		DispatchKeyValue(timer, "show_in_hud", "1");
		SetEntProp(timer, Prop_Data, "m_nSetupTimeLength", ph_setup_time.IntValue);
		SetEntProp(timer, Prop_Data, "m_nTimerInitialLength", ph_round_time.IntValue);
		SetEntProp(timer, Prop_Data, "m_nTimerMaxLength", ph_round_time.IntValue);
		
		if (DispatchSpawn(timer))
		{
			AcceptEntityInput(timer, "Enable");
			
			PSM_HookSingleEntityOutput(timer, "OnSetupFinished", EntityOutput_OnSetupFinished, true);
			PSM_HookSingleEntityOutput(timer, "OnFinished", EntityOutput_OnFinished, true);
		}
	}
	
	if (ph_hunter_setup_freeze.BoolValue)
	{
		for (int client = 1; client <= MaxClients; client++)
		{
			if (!IsClientInGame(client))
				continue;
			
			if (TF2_GetClientTeam(client) != TFTeam_Hunters)
				continue;
			
			TF2Attrib_AddCustomPlayerAttribute(client, "no_attack", 1.0);
		}
	}
}

static void RevealProp(int prop)
{
	g_IsRevealed[prop] = true;

	SetEdictFlags(prop, GetEdictFlags(prop) | FL_EDICT_ALWAYS);
	SetEntProp(prop, Prop_Send, "m_bGlowEnabled", true);

	// An annotation only follows entities that the client has already received
	PSM_CreateTimer(REVEAL_ANNOTATION_DELAY, Timer_ShowRevealAnnotation, GetClientSerial(prop));
}

static void Timer_ShowRevealAnnotation(Handle timer, int serial)
{
	int prop = GetClientFromSerial(serial);
	if (prop == 0 || !g_IsRevealed[prop])
		return;

	Event annotation = CreateEvent("show_annotation");
	if (!annotation)
		return;

	char model[PLATFORM_MAX_PATH];
	PHPlayer(prop).GetEffectiveModelName(model, sizeof(model));
	GetModelTidyName(model, model, sizeof(model));

	float origin[3];
	GetClientAbsOrigin(prop, origin);

	annotation.SetInt("id", prop);
	annotation.SetInt("follow_entindex", prop);
	annotation.SetFloat("worldPosX", origin[0]);
	annotation.SetFloat("worldPosY", origin[1]);
	annotation.SetFloat("worldPosZ", origin[2]);
	annotation.SetFloat("lifetime", mp_bonusroundtime.FloatValue - REVEAL_ANNOTATION_DELAY);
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
	SetEdictFlags(client, GetEdictFlags(client) & ~FL_EDICT_ALWAYS);
	SetEntProp(client, Prop_Send, "m_bGlowEnabled", false);
}

static void Timer_PropPostSpawn(Handle timer, int serial)
{
	int client = GetClientFromSerial(serial);
	if (client != 0)
	{
		SetEntProp(client, Prop_Send, "m_bDrawViewmodel", false);
		
		// Enable thirdperson
		SetVariantInt(PHPlayer(client).InForcedTauntCam);
		AcceptEntityInput(client, "SetForcedTauntCam");
		
		// Apply gameplay conditions
		TF2_AddCondition(client, TFCond_SpawnOutline);
		
		if (ph_prop_afterburn_immune.BoolValue)
			TF2_AddCondition(client, TFCond_AfterburnImmune);
	}
}

static void KillControlPointBonusTimer()
{
	if (g_ControlPointBonusTimer)
		PSM_KillTimer(g_ControlPointBonusTimer);
	
	g_ControlPointBonusTimer = null;
}

static Action Timer_RefreshControlPointBonus(Handle timer)
{
	if (timer != g_ControlPointBonusTimer)
		return Plugin_Stop;
	
	for (int client = 1; client <= MaxClients; client++)
	{
		PHPlayer(client).HasReceivedBonus = false;
	}
	
	CPrintToChatAll("%s %t", PLUGIN_TAG, "PH_Bonus_Refreshed");
	
	return Plugin_Continue;
}

static Action EntityOutput_OnSetupFinished(const char[] output, int caller, int activator, float delay)
{
	g_InSetup = false;
	
	// Setup control point bonus
	g_ControlPointBonusTimer = PSM_CreateTimer(ph_bonus_refresh_interval.FloatValue, Timer_RefreshControlPointBonus, _, TIMER_REPEAT);
	TriggerTimer(g_ControlPointBonusTimer);
	
	if (IsSeekingTime())
		SDKHooks_SetControlPointGlowsEnabled(true);
	
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;
		
		if (TF2_GetClientTeam(client) != TFTeam_Hunters)
			continue;
		
		TF2Attrib_RemoveCustomPlayerAttribute(client, "no_attack");
	}
	
	// Trigger named relays
	char relayName[64];
	ph_relay_name.GetString(relayName, sizeof(relayName));
	
	if (relayName[0] != EOS)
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
	
	// Open all doors in the map
	if (ph_open_doors_after_setup.BoolValue)
	{
		int door = -1;
		while ((door = FindEntityByClassname(door, "func_door")) != -1)
		{
			AcceptEntityInput(door, "Open");
		}
	}
	
	// End the truce
	GameRules_SetProp("m_bTruceActive", false);
	
	return Plugin_Continue;
}

static Action EntityOutput_OnFinished(const char[] output, int caller, int activator, float delay)
{
	SetWinningTeam(TFTeam_Props);
	
	return Plugin_Continue;
}
