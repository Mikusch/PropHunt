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

void Console_Init()
{
	RegAdminCmd("sm_getmodel", ConCmd_GetModel, ADMFLAG_CHEATS);
	RegAdminCmd("sm_setmodel", ConCmd_SetModel, ADMFLAG_CHEATS);
	RegAdminCmd("sm_toggleproplock", ConCmd_TogglePropLock, ADMFLAG_CHEATS);
	RegAdminCmd("sm_reloadconfigs", ConCmd_ReloadConfigs, ADMFLAG_CONFIG);
	
	PSM_AddCommandListener(CommandListener_Build, "build");
	PSM_AddCommandListener(CommandListener_BlockInFreecam, "voicemenu");
	PSM_AddCommandListener(CommandListener_BlockInFreecam, "taunt");
	PSM_AddCommandListener(CommandListener_BlockInFreecam, "weapon_taunt");
	PSM_AddCommandListener(CommandListener_JoinClass, "joinclass");
	
	PSM_AddMultiTargetFilter("@prop", MultiTargetFilter_FilterProps, "PH_Target_Props", true);
	PSM_AddMultiTargetFilter("@props", MultiTargetFilter_FilterProps, "PH_Target_Props", true);
	PSM_AddMultiTargetFilter("@hunters", MultiTargetFilter_FilterHunters, "PH_Target_Hunters", true);
	PSM_AddMultiTargetFilter("@hunter", MultiTargetFilter_FilterHunters, "PH_Target_Hunters", true);
}

static Action ConCmd_GetModel(int client, int args)
{
	if (!PSM_IsEnabled())
		return Plugin_Continue;
	
	if (args < 1)
	{
		ReplyToCommand(client, "[SM] Usage: sm_getmodel <#userid|name>");
		return Plugin_Handled;
	}
	
	char target[MAX_TARGET_LENGTH];
	GetCmdArg(1, target, sizeof(target));
	
	char target_name[MAX_TARGET_LENGTH];
	int target_list[MAXPLAYERS + 1], target_count;
	bool tn_is_ml;
	
	if ((target_count = ProcessTargetString(target, client, target_list, sizeof(target_list), COMMAND_FILTER_ALIVE, target_name, sizeof(target_name), tn_is_ml)) <= 0)
	{
		ReplyToTargetError(client, target_count);
		return Plugin_Handled;
	}
	
	bool replied;
	
	for (int i = 0; i < target_count; i++)
	{
		char model[PLATFORM_MAX_PATH];
		if (GetEntPropString(target_list[i], Prop_Send, "m_iszCustomModel", model, sizeof(model)) > 0)
		{
			CReplyToCommand(client, "%s %t", PLUGIN_TAG, "PH_Command_GetModel_Success", target_list[i], model);
			replied = true;
		}
	}
	
	if (!replied)
	{
		CReplyToCommand(client, "%s %t", PLUGIN_TAG, "PH_Command_GetModel_NoModelSet");
	}
	
	return Plugin_Handled;
}

static Action ConCmd_SetModel(int client, int args)
{
	if (!PSM_IsEnabled())
		return Plugin_Continue;
	
	if (args < 2)
	{
		ReplyToCommand(client, "[SM] Usage: sm_setmodel <#userid|name> <model>");
		return Plugin_Handled;
	}
	
	char target[MAX_TARGET_LENGTH], model[PLATFORM_MAX_PATH];
	GetCmdArg(1, target, sizeof(target));
	GetCmdArg(2, model, sizeof(model));
	
	char target_name[MAX_TARGET_LENGTH];
	int target_list[MAXPLAYERS + 1], target_count;
	bool tn_is_ml;
	
	if ((target_count = ProcessTargetString(target, client, target_list, sizeof(target_list), COMMAND_FILTER_ALIVE, target_name, sizeof(target_name), tn_is_ml)) <= 0)
	{
		ReplyToTargetError(client, target_count);
		return Plugin_Handled;
	}
	
	for (int i = 0; i < target_count; i++)
	{
		if (model[0])
			SetCustomModel(target_list[i], model, Prop_None, -1);
		else
			ClearCustomModel(target_list[i], true);
	}
	
	char modelTidyName[PLATFORM_MAX_PATH];
	GetModelTidyName(model, modelTidyName, sizeof(modelTidyName));
	
	if (tn_is_ml)
	{
		CShowActivity2(client, "{default}" ... PLUGIN_TAG ... " ", "%t", "PH_Command_SetModel_Success", modelTidyName, target_name);
	}
	else
	{
		CShowActivity2(client, "{default}" ... PLUGIN_TAG ... " ", "%t", "PH_Command_SetModel_Success", modelTidyName, "_s", target_name);
	}
	
	return Plugin_Handled;
}

static Action ConCmd_TogglePropLock(int client, int args)
{
	if (!PSM_IsEnabled())
		return Plugin_Continue;
	
	if (args < 2)
	{
		ReplyToCommand(client, "[SM] Usage: sm_toggleproplock <#userid|name> <1|0>");
		return Plugin_Handled;
	}
	
	char target[MAX_TARGET_LENGTH];
	GetCmdArg(1, target, sizeof(target));
	bool toggle = GetCmdArgInt(2) != 0;
	
	char target_name[MAX_TARGET_LENGTH];
	int target_list[MAXPLAYERS + 1], target_count;
	bool tn_is_ml;
	
	if ((target_count = ProcessTargetString(target, client, target_list, sizeof(target_list), COMMAND_FILTER_ALIVE, target_name, sizeof(target_name), tn_is_ml)) <= 0)
	{
		ReplyToTargetError(client, target_count);
		return Plugin_Handled;
	}
	
	for (int i = 0; i < target_count; i++)
	{
		if (TF2_GetClientTeam(target_list[i]) == TFTeam_Props)
			PHPlayer(target_list[i]).TogglePropLock(toggle);
	}
	
	if (tn_is_ml)
	{
		CShowActivity2(client, "{default}" ... PLUGIN_TAG ... " ", "%t", "PH_Command_TogglePropLock_Success", target_name);
	}
	else
	{
		CShowActivity2(client, "{default}" ... PLUGIN_TAG ... " ", "%t", "PH_Command_TogglePropLock_Success", "_s", target_name);
	}
	
	return Plugin_Handled;
}

static Action ConCmd_ReloadConfigs(int client, int args)
{
	if (!PSM_IsEnabled())
		return Plugin_Continue;
	
	ReadPropConfig();
	ReadMapConfig();
	
	CReplyToCommand(client, "%s %t", PLUGIN_TAG, "PH_Command_ReloadConfig_Success");
	
	return Plugin_Handled;
}

static Action CommandListener_Build(int client, const char[] command, int argc)
{
	if (argc < 1)
		return Plugin_Continue;
	
	if (TF2_GetPlayerClass(client) != TFClass_Engineer)
		return Plugin_Continue;
	
	char arg[8];
	GetCmdArg(1, arg, sizeof(arg));
	
	TFObjectType type = view_as<TFObjectType>(StringToInt(arg));
	
	// Prevent Engineers from building sentry guns
	if (type == TFObject_Sentry)
	{
		EmitGameSoundToClient(client, "Player.DenyWeaponSelection");
		return Plugin_Handled;
	}
	
	return Plugin_Continue;
}

static Action CommandListener_BlockInFreecam(int client, const char[] command, int argc)
{
	if (client != 0 && IsClientInGame(client) && PHPlayer(client).IsInFreecam())
		return Plugin_Handled;

	return Plugin_Continue;
}

static Action CommandListener_JoinClass(int client, const char[] command, int argc)
{
	if (client != 0 && g_InSetup)
		RequestFrame(RequestFrameCallback_SpawnInSetup, GetClientSerial(client));

	return Plugin_Continue;
}

static void RequestFrameCallback_SpawnInSetup(int serial)
{
	int client = GetClientFromSerial(serial);
	if (client == 0 || !g_InSetup || GameRules_GetRoundState() != RoundState_Stalemate || IsPlayerAlive(client) || GetEntProp(client, Prop_Send, "m_iDesiredPlayerClass") == view_as<int>(TFClass_Unknown))
		return;

	TFTeam team = TF2_GetClientTeam(client);
	if (team == TFTeam_Props ? g_IsLastPropStanding : (team != TFTeam_Hunters || PHPlayer(client).WasPropThisRound))
		return;

	TF2_RespawnPlayer(client);

	if (team == TFTeam_Hunters && ph_hunter_setup_freeze.BoolValue)
		TF2Attrib_AddCustomPlayerAttribute(client, "no_attack", 1.0);
}

static bool MultiTargetFilter_FilterProps(const char[] pattern, ArrayList clients)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && TF2_GetClientTeam(client) == TFTeam_Props)
			clients.Push(client);
	}
	
	return clients.Length > 0;
}

static bool MultiTargetFilter_FilterHunters(const char[] pattern, ArrayList clients)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && TF2_GetClientTeam(client) == TFTeam_Hunters)
			clients.Push(client);
	}
	
	return clients.Length > 0;
}
