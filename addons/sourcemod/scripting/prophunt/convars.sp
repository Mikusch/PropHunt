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

void ConVars_Init()
{
	CreateConVar("ph_version", PLUGIN_VERSION, "PropHunt Neu version", FCVAR_SPONLY | FCVAR_REPLICATED | FCVAR_NOTIFY | FCVAR_DONTRECORD);
	CreateConVar("ph_enabled", "1", "When set, the plugin will be enabled.");
	
	ph_prop_min_size = CreateConVar("ph_prop_min_size", "40.0", "Minimum allowed size of props for them to be selectable.");
	ph_prop_max_size = CreateConVar("ph_prop_max_size", "400.0", "Maximum allowed size of props for them to be selectable.");
	ph_prop_select_distance = CreateConVar("ph_prop_select_distance", "128.0", "Minimum required distance to a prop for it to be selectable, in HU.");
	ph_prop_max_health = CreateConVar("ph_prop_max_health", "300", "Maximum health of props, regardless of prop size. Set to 0 to unrestrict health.");
	ph_prop_afterburn_immune = CreateConVar("ph_prop_afterburn_immune", "1", "When set, props do not take afterburn damage.");
	ph_prop_proplock_enabled = CreateConVar("ph_prop_proplock_enabled", "1", "When set, props are allowed to freeze in place.");
	ph_prop_freecam_enabled = CreateConVar("ph_prop_freecam_enabled", "1", "When set, locked props are allowed to fly their camera around freely.");
	ph_prop_decoy_max = CreateConVar("ph_prop_decoy_max", "2", "Maximum number of decoys each prop can have at once. Set to 0 to disable decoys.", _, true, 0.0);
	ph_prop_decoy_cooldown = CreateConVar("ph_prop_decoy_cooldown", "5.0", "Time between placing decoys, in seconds.", _, true, 0.0);
	ph_prop_decoy_stun_duration = CreateConVar("ph_prop_decoy_stun_duration", "5.0", "Duration of the stun on the Hunter who destroys a decoy, in seconds. Set to 0 to disable the stun.", _, true, 0.0);
	ph_taunt_cooldown = CreateConVar("ph_taunt_cooldown", "5.0", "Time between taunts, in seconds.", _, true, 0.0);
	ph_hunter_damage_modifier_gun = CreateConVar("ph_hunter_damage_modifier_gun", "0.33", "Modifier of self-damage taken from bullets.");
	ph_hunter_damage_modifier_melee = CreateConVar("ph_hunter_damage_modifier_melee", "0.15", "Modifier of self-damage taken from melees.");
	ph_hunter_damage_modifier_flamethrower = CreateConVar("ph_hunter_damage_modifier_flamethrower", "0.2", "Modifier of self-damage taken from Flame Throwers.");
	ph_hunter_damage_modifier_projectile = CreateConVar("ph_hunter_damage_modifier_projectile", "0.33", "Modifier of self-damage taken from projectiles.");
	ph_hunter_damage_modifier_scoutprimary_push = CreateConVar("ph_hunter_damage_modifier_scoutprimary_push", "5.0", "Modifier of self-damage taken from the Shortstop's shove ability.");
	ph_hunter_setup_freeze = CreateConVar("ph_hunter_setup_freeze", "1", "When set, prevent Hunter movement during setup.");
	ph_last_prop_speed_boost = CreateConVar("ph_last_prop_speed_boost", "1", "When set, the last prop receives a speed boost.");
	ph_last_prop_stun_duration = CreateConVar("ph_last_prop_stun_duration", "15.0", "Duration of the stun on all Hunters when only one prop is left, in seconds. The round timer is extended by the same amount. Set to 0 to disable the stun.", _, true, 0.0);
	ph_chat_tip_interval = CreateConVar("ph_chat_tip_interval", "240.0", "Interval at which tips are printed in chat, in seconds. Set to 0 to disable chat tips.");
	ph_bonus_refresh_interval = CreateConVar("ph_bonus_refresh_interval", "60.0", "Interval at which the control point bonus refreshes, in seconds.");
	ph_healing_modifier = CreateConVar("ph_healing_modifier", "0.25", "Modifier of the amount of healing received from continuous healing sources.");
	ph_flamethrower_velocity = CreateConVar("ph_flamethrower_velocity", "300.0", "Velocity to add to the player while firing the Flame Thrower. Set to 0 to disable Flame Thrower flying.");
	ph_open_doors_after_setup = CreateConVar("ph_open_doors_after_setup", "1", "When set, open all doors after setup time ends.");
	ph_setup_truce = CreateConVar("ph_setup_truce", "0", "When set, props can not be damaged during setup.");
	ph_setup_time = CreateConVar("ph_setup_time", "45", "Length of the setup time, in seconds.");
	ph_round_time = CreateConVar("ph_round_time", "225", "Length of the round time, in seconds.");
	ph_relay_name = CreateConVar("ph_relay_name", "hidingover", "Name of the relay to trigger when setup time ends.");
	ph_gravity_modifier = CreateConVar("ph_gravity_modifier", "0.625", "Modifier to player gravity.");

	mp_bonusroundtime = FindConVar("mp_bonusroundtime");
	tf_arena_round_time = FindConVar("tf_arena_round_time");
	tf_avoidteammates = FindConVar("tf_avoidteammates");

	PSM_AddConVarChangeHook(ph_prop_afterburn_immune, ConVarChanged_PropAfterburnImmune);
	PSM_AddConVarChangeHook(ph_prop_proplock_enabled, ConVarChanged_PropPropLockEnabled);
	PSM_AddConVarChangeHook(ph_prop_freecam_enabled, ConVarChanged_PropFreecamEnabled);
	PSM_AddConVarChangeHook(ph_chat_tip_interval, ConVarChanged_ChatTipInterval);
	PSM_AddConVarChangeHook(ph_gravity_modifier, ConVarChanged_GravityModifier);
	
	PSM_AddEnforcedConVar("tf_arena_round_time", "0");
	PSM_AddEnforcedConVar("tf_arena_override_cap_enable_time", "0");
	PSM_AddEnforcedConVar("tf_arena_use_queue", "0");
	PSM_AddEnforcedConVar("tf_arena_first_blood", "0");
	PSM_AddEnforcedConVar("tf_weapon_criticals", "0");
	PSM_AddEnforcedConVar("mp_show_voice_icons", "0");
	PSM_AddEnforcedConVar("mp_forcecamera", "1");
	PSM_AddEnforcedConVar("sv_noclipspeed", "1");
}

static void ConVarChanged_PropFreecamEnabled(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (!convar.BoolValue)
	{
		for (int client = 1; client <= MaxClients; client++)
		{
			if (IsClientInGame(client))
				PHPlayer(client).ToggleFreecam(false);
		}
	}
}

static void ConVarChanged_PropAfterburnImmune(ConVar convar, const char[] oldValue, const char[] newValue)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;
		
		if (TF2_GetClientTeam(client) != TFTeam_Props)
			continue;
		
		if (convar.BoolValue)
			TF2_AddCondition(client, TFCond_AfterburnImmune);
		else
			TF2_RemoveCondition(client, TFCond_AfterburnImmune);
	}
}

static void ConVarChanged_PropPropLockEnabled(ConVar convar, const char[] oldValue, const char[] newValue)
{
	if (!convar.BoolValue)
	{
		for (int client = 1; client <= MaxClients; client++)
		{
			if (!IsClientInGame(client))
				continue;
			
			if (!IsPlayerAlive(client))
				continue;
			
			PHPlayer(client).TogglePropLock(false);
		}
	}
}

static void ConVarChanged_ChatTipInterval(ConVar convar, const char[] oldValue, const char[] newValue)
{
	delete g_ChatTipTimer;
	
	if (convar.FloatValue > 0)
		g_ChatTipTimer = CreateTimer(convar.FloatValue, Timer_PrintChatTip, _, TIMER_REPEAT | TIMER_FLAG_NO_MAPCHANGE);
}

static void ConVarChanged_GravityModifier(ConVar convar, const char[] oldValue, const char[] newValue)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client))
			continue;
		
		SetEntityGravity(client, convar.FloatValue);
	}
}
