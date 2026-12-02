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

static Handle g_CTFSpellBook_CastSelfHeal;
static Handle g_CTeamplayRules_SetSwitchTeams;
static Handle g_CBaseEntity_GetDamage;
static Handle g_CBaseEntity_WorldSpaceCenter;
static Handle g_CTFWeaponBaseGun_GetProjectileDamage;

void SDKCalls_Init(GameData gamedata)
{
	g_CTFSpellBook_CastSelfHeal = PrepSDKCall_CTFSpellBook_CastSelfHeal(gamedata);
	g_CTeamplayRules_SetSwitchTeams = PrepSDKCall_CTeamplayRules_SetSwitchTeams(gamedata);
	g_CBaseEntity_GetDamage = PrepSDKCall_CBaseEntity_GetDamage(gamedata);
	g_CBaseEntity_WorldSpaceCenter = PrepSDKCall_CBaseEntity_WorldSpaceCenter(gamedata);
	g_CTFWeaponBaseGun_GetProjectileDamage = PrepSDKCall_CTFWeaponBaseGun_GetProjectileDamage(gamedata);
}

static Handle PrepSDKCall_CTFSpellBook_CastSelfHeal(GameData gamedata)
{
	StartPrepSDKCall(SDKCall_Static);
	PrepSDKCall_SetFromConf(gamedata, SDKConf_Signature, "CTFSpellBook::CastSelfHeal");
	PrepSDKCall_AddParameter(SDKType_CBaseEntity, SDKPass_Pointer);
	PrepSDKCall_SetReturnInfo(SDKType_Bool, SDKPass_ByValue);
	
	Handle call = EndPrepSDKCall();
	if (!call)
		LogError("Failed to create SDKCall: CTFSpellBook::CastSelfHeal");
	
	return call;
}

static Handle PrepSDKCall_CTeamplayRules_SetSwitchTeams(GameData gamedata)
{
	StartPrepSDKCall(SDKCall_GameRules);
	PrepSDKCall_SetFromConf(gamedata, SDKConf_Virtual, "CTeamplayRules::SetSwitchTeams");
	PrepSDKCall_AddParameter(SDKType_Bool, SDKPass_ByValue);
	
	Handle call = EndPrepSDKCall();
	if (!call)
		LogError("Failed to create SDKCall: CTeamplayRules::SetSwitchTeams");
	
	return call;
}

static Handle PrepSDKCall_CBaseEntity_GetDamage(GameData gamedata)
{
	StartPrepSDKCall(SDKCall_Entity);
	PrepSDKCall_SetFromConf(gamedata, SDKConf_Virtual, "CBaseEntity::GetDamage");
	PrepSDKCall_SetReturnInfo(SDKType_Float, SDKPass_ByValue);
	
	Handle call = EndPrepSDKCall();
	if (!call)
		LogError("Failed to create SDKCall: CBaseEntity::GetDamage");

	return call;
}

static Handle PrepSDKCall_CBaseEntity_WorldSpaceCenter(GameData gamedata)
{
	StartPrepSDKCall(SDKCall_Entity);
	PrepSDKCall_SetFromConf(gamedata, SDKConf_Virtual, "CBaseEntity::WorldSpaceCenter");
	PrepSDKCall_SetReturnInfo(SDKType_Vector, SDKPass_ByRef);
	
	Handle call = EndPrepSDKCall();
	if (!call)
		LogError("Failed to create SDKCall: CBaseEntity::WorldSpaceCenter");
	
	return call;
}

static Handle PrepSDKCall_CTFWeaponBaseGun_GetProjectileDamage(GameData gamedata)
{
	StartPrepSDKCall(SDKCall_Entity);
	PrepSDKCall_SetFromConf(gamedata, SDKConf_Virtual, "CTFWeaponBaseGun::GetProjectileDamage");
	PrepSDKCall_SetReturnInfo(SDKType_Float, SDKPass_ByValue);
	
	Handle call = EndPrepSDKCall();
	if (!call)
		LogError("Failed to create SDKCall: CTFWeaponBaseGun::GetProjectileDamage");
	
	return call;
}

bool SDKCall_CTFSpellBook_CastSelfHeal(int player)
{
	return g_CTFSpellBook_CastSelfHeal ? SDKCall(g_CTFSpellBook_CastSelfHeal, player) : false;
}

void SDKCall_CTeamplayRules_SetSwitchTeams(bool shouldSwitch)
{
	if (g_CTeamplayRules_SetSwitchTeams)
		SDKCall(g_CTeamplayRules_SetSwitchTeams, shouldSwitch);
}

float SDKCall_CBaseEntity_GetDamage(int entity)
{
	return g_CBaseEntity_GetDamage ? SDKCall(g_CBaseEntity_GetDamage, entity) : 0.0;
}

void SDKCall_CBaseEntity_WorldSpaceCenter(int entity, float center[3])
{
	if (g_CBaseEntity_WorldSpaceCenter)
		SDKCall(g_CBaseEntity_WorldSpaceCenter, entity, center);
	else
		GetEntPropVector(entity, Prop_Data, "m_vecAbsOrigin", center);
}

float SDKCall_CTFWeaponBaseGun_GetProjectileDamage(int weapon)
{
	return g_CTFWeaponBaseGun_GetProjectileDamage ? SDKCall(g_CTFWeaponBaseGun_GetProjectileDamage, weapon) : 0.0;
}
