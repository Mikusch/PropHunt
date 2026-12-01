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

any Min(any a, any b)
{
	return (a <= b) ? a : b;
}

any Max(any a, any b)
{
	return (a >= b) ? a : b;
}

bool FClassnameIs(int entity, const char[] classname)
{
	char cls[64];
	return GetEntityClassname(entity, cls, sizeof(cls)) && StrEqual(cls, classname);
}

bool IsFakeProp(int entity)
{
	if (entity <= MaxClients || !IsValidEntity(entity))
		return false;

	int owner = GetEntPropEnt(entity, Prop_Data, "m_hOwnerEntity");
	return IsEntityClient(owner) && g_FakeProp[owner] == EntIndexToEntRef(entity);
}

bool IsDecoy(int entity)
{
	if (entity <= MaxClients || !IsValidEntity(entity))
		return false;

	return g_Decoys.FindValue(EntIndexToEntRef(entity)) != -1;
}

void SetFreecamNetworking(int client, bool freecam)
{
	if (freecam)
	{
		SafeProxy_SetPropVectorCallback(client, "tfnonlocaldata.m_vecOrigin", SafeProxyCallback_FreecamOrigin);
		SafeProxy_SetPropFloatCallback(client, "tfnonlocaldata.m_vecOrigin[2]", SafeProxyCallback_FreecamOriginZ);

		// Damage numbers and hit sounds need the player, wherever the camera is
		SafeProxy_SetTransmit(client, SafeProxyTransmit_Force);

		CFakeProp prop = PHPlayer(client).GetLockedProp();
		if (prop.IsValid())
		{
			// The camera can leave the body's PVS
			SafeProxy_SetTransmit(prop.index, SafeProxyTransmit_Force, client);
			SafeProxy_SetProp(prop.index, "m_bGlowEnabled", true, client);
		}
	}
	else
	{
		SafeProxy_UnsetProp(client, "tfnonlocaldata.m_vecOrigin");
		SafeProxy_UnsetProp(client, "tfnonlocaldata.m_vecOrigin[2]");
		SafeProxy_UnsetTransmit(client);

		CFakeProp prop = PHPlayer(client).GetLockedProp();
		if (prop.IsValid())
		{
			SafeProxy_UnsetTransmit(prop.index, client);
			SafeProxy_UnsetProp(prop.index, "m_bGlowEnabled", client);
		}
	}
}

static bool ShouldHideFreecam(int client, int viewer)
{
	if (viewer == client)
		return false;

	int mode = GetEntProp(viewer, Prop_Send, "m_iObserverMode");
	return (mode != OBS_MODE_IN_EYE && mode != OBS_MODE_CHASE) || GetEntPropEnt(viewer, Prop_Send, "m_hObserverTarget") != client;
}

static Action SafeProxyCallback_FreecamOrigin(int client, const char[] prop, float value[3], int viewer, int element)
{
	if (!ShouldHideFreecam(client, viewer))
		return Plugin_Continue;

	PHPlayer(client).GetBodyOrigin(value);
	return Plugin_Changed;
}

static Action SafeProxyCallback_FreecamOriginZ(int client, const char[] prop, float &value, int viewer, int element)
{
	if (!ShouldHideFreecam(client, viewer))
		return Plugin_Continue;

	float origin[3];
	PHPlayer(client).GetBodyOrigin(origin);
	value = origin[2];
	return Plugin_Changed;
}

void DestroyAllDecoys()
{
	while (g_Decoys.Length > 0)
	{
		int decoy = EntRefToEntIndex(g_Decoys.Get(0));
		g_Decoys.Erase(0);

		if (decoy != -1)
			CFakeProp(decoy).Destroy();
	}
}

bool IsProp(int entity)
{
	if (IsEntityClient(entity))
		return IsClientInGame(entity) && IsPlayerAlive(entity) && TF2_GetClientTeam(entity) == TFTeam_Props;

	return IsFakeProp(entity) || IsDecoy(entity);
}

void PrecacheParticleSystem(const char[] name)
{
	int table = FindStringTable("ParticleEffectNames");
	if (FindStringIndex(table, name) != INVALID_STRING_INDEX)
		return;

	bool save = LockStringTables(false);
	AddToStringTable(table, name);
	LockStringTables(save);
}

void TE_TFParticleEffect(const char[] name, const float origin[3])
{
	int index = FindStringIndex(FindStringTable("ParticleEffectNames"), name);
	if (index == INVALID_STRING_INDEX)
		return;

	TE_Start("TFParticleEffect");
	TE_WriteFloat("m_vecOrigin[0]", origin[0]);
	TE_WriteFloat("m_vecOrigin[1]", origin[1]);
	TE_WriteFloat("m_vecOrigin[2]", origin[2]);
	TE_WriteFloat("m_vecStart[0]", origin[0]);
	TE_WriteFloat("m_vecStart[1]", origin[1]);
	TE_WriteFloat("m_vecStart[2]", origin[2]);
	TE_WriteAngles("m_vecAngles", ZERO_VECTOR);
	TE_WriteNum("m_iParticleSystemIndex", index);
	TE_WriteNum("entindex", -1);	// Otherwise the effect follows the world
	TE_WriteNum("m_iAttachType", 0);
	TE_WriteNum("m_iAttachmentPointIndex", 0);
	TE_WriteNum("m_bResetParticles", 0);
	TE_WriteNum("m_bCustomColors", 0);
	TE_WriteNum("m_bControlPoint1", 0);
	TE_SendToAll();
}

bool IntersectRayWithStaticProp(int index, const float start[3], const float end[3], float &fraction)
{
	float mins[3], maxs[3];
	if (!StaticProp_GetWorldSpaceBounds(index, mins, maxs))
		return false;

	float enter = 0.0, leave = 1.0;
	for (int i = 0; i < 3; i++)
	{
		float delta = end[i] - start[i];
		if (delta == 0.0)
		{
			if (start[i] < mins[i] || start[i] > maxs[i])
				return false;

			continue;
		}

		float near = ((delta > 0.0 ? mins[i] : maxs[i]) - start[i]) / delta;
		float far = ((delta > 0.0 ? maxs[i] : mins[i]) - start[i]) / delta;
		
		if (near > enter)
			enter = near;
		
		if (far < leave)
			leave = far;
	}
	
	fraction = enter;
	return enter <= leave;
}

Address DereferencePointer(Address addr)
{
#if SOURCEMOD_V_MAJOR > 1 || SOURCEMOD_V_MINOR >= 13
	return LoadAddressFromAddress(addr);
#else
	return view_as<Address>(LoadFromAddress(addr, NumberType_Int32));
#endif
}

Address GetWeaponData(int weapon)
{
	int weaponMode = GetEntData(weapon, GetOffset("CTFWeaponBase::m_iWeaponMode"));
	Address weaponInfo = DereferencePointer(GetEntityAddress(weapon) + view_as<Address>(GetOffset("CTFWeaponBase::m_pWeaponInfo")));
	return weaponInfo + view_as<Address>(GetStructOffset("sizeof(WeaponData_t)") * weaponMode);
}

int GetWeaponDamage(int weapon)
{
	// m_pWeaponInfo->GetWeaponData( m_iWeaponMode ).m_nDamage
	return LoadFromAddress(GetWeaponData(weapon) + view_as<Address>(GetStructOffset("WeaponData_t::m_nDamage")), NumberType_Int32);
}

int GetWeaponBulletsPerShot(int weapon)
{
	// m_pWeaponInfo->GetWeaponData( m_iWeaponMode ).m_nBulletsPerShot
	return LoadFromAddress(GetWeaponData(weapon) + view_as<Address>(GetStructOffset("WeaponData_t::m_nBulletsPerShot")), NumberType_Int32);
}

float GetWeaponTimeFireDelay(int weapon)
{
	// m_pWeaponInfo->GetWeaponData( m_iWeaponMode ).m_flTimeFireDelay
	return view_as<float>(LoadFromAddress(GetWeaponData(weapon) + view_as<Address>(GetStructOffset("WeaponData_t::m_flTimeFireDelay")), NumberType_Int32));
}

int GetPlayerFromSharedAddress(Address pShared)
{
	Address offset = view_as<Address>(FindSendPropInfo("CTFPlayer", "m_Shared"));
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && GetEntityAddress(client) + offset == pShared)
			return client;
	}
	
	return -1;
}

bool GetConfigByModel(const char[] model, PropConfig config)
{
	for (int i = 0; i < g_PropConfigs.Length; i++)
	{
		if (g_PropConfigs.GetArray(i, config) > 0)
		{
			// Try to fetch config by exact match first
			if (config.model[0] != EOS && StrEqual(config.model, model))
				return true;
			
			// Then, try the regular expression
			if (config.regex && config.regex.Match(model) > 0)
				return true;
		}
	}
	
	return false;
}

bool IsPropBlacklisted(const char[] model)
{
	PropConfig config;
	return GetConfigByModel(model, config) && config.blacklist;
}

void GetModelTidyName(const char[] model, char[] buffer, int maxlength)
{
	// Always copy first
	strcopy(buffer, maxlength, model);
	
	// Remove models/ at the start
	if (StrContains(buffer, "models/") == 0)
		strcopy(buffer, maxlength, buffer[7]);
	
	// Remove .mdl at the end
	int start = StrContains(buffer, ".mdl");
	if (start != -1)
		buffer[start] = EOS;
}

bool IsEntityClient(int entity)
{
	return 0 < entity <= MaxClients;
}

int GetPlayerMaxHealth(int client)
{
	return GetEntProp(GetPlayerResourceEntity(), Prop_Send, "m_iMaxHealth", _, client);
}

int GetEntityHealth(int entity)
{
	return GetEntProp(entity, Prop_Data, "m_iHealth");
}

void AddEntityHealth(int entity, int amount)
{
	SetEntityHealth(entity, GetEntityHealth(entity) + amount);
}

int GetEntitySkin(int entity)
{
	if (HasEntProp(entity, Prop_Data, "m_nForcedSkin"))
	{
		int forcedSkin = GetEntProp(entity, Prop_Data, "m_nForcedSkin");
		if (forcedSkin == 0)
			return GetEntProp(entity, Prop_Data, "m_nSkin");
		else
			return GetEntProp(entity, Prop_Data, "m_nForcedSkin");
	}
	else
	{
		return GetEntProp(entity, Prop_Data, "m_nSkin");
	}
}

int CountCharInString(const char[] string, char letter)
{
	int i, count;
	while (string[i] != EOS)
	{
		if (string[i++] == letter)
			count++;
	}
	return count;
}

bool GetMapConfigFilepath(char[] filePath, int length)
{
	char mapName[PLATFORM_MAX_PATH];
	GetCurrentMap(mapName, sizeof(mapName));
	GetMapDisplayName(mapName, mapName, sizeof(mapName));
	
	int partsCount = CountCharInString(mapName, '_') + 1;
	
	// Split map prefix and first part of its name (e.g. pl_hightower)
	char[][] nameParts = new char[partsCount][PLATFORM_MAX_PATH];
	ExplodeString(mapName, "_", nameParts, partsCount, PLATFORM_MAX_PATH);
	
	// Start to stitch name parts together
	char tidyMapName[PLATFORM_MAX_PATH];
	char filePathBuffer[PLATFORM_MAX_PATH];
	strcopy(tidyMapName, sizeof(tidyMapName), nameParts[0]);
	
	// Build file path
	BuildPath(Path_SM, tidyMapName, sizeof(tidyMapName), MAP_CONFIG_FILEPATH, tidyMapName);
	
	for (int i = 1; i < partsCount; i++)
	{
		Format(tidyMapName, sizeof(tidyMapName), "%s_%s", tidyMapName, nameParts[i]);
		Format(filePathBuffer, sizeof(filePathBuffer), "%s.cfg", tidyMapName);
		
		// Find the most specific config
		if (FileExists(filePathBuffer))
			strcopy(filePath, length, filePathBuffer);
	}
	
	return FileExists(filePath);
}

void PrintKeyHintText(int client, const char[] format, any...)
{
	char buffer[256];
	SetGlobalTransTarget(client);
	VFormat(buffer, sizeof(buffer), format, 3);
	
	BfWrite bf = UserMessageToBfWrite(StartMessageOne("KeyHintText", client));
	bf.WriteByte(1); // One message
	bf.WriteString(buffer);
	EndMessage();
}

void SetWinningTeam(TFTeam team)
{
	int round_win = CreateEntityByName("game_round_win");
	if (round_win != -1)
	{
		DispatchKeyValue(round_win, "force_map_reset", "1");
		SetEntProp(round_win, Prop_Data, "m_iTeamNum", team);
		
		AcceptEntityInput(round_win, "RoundWin");
		RemoveEntity(round_win);
	}
}

bool CanPlayerChangeProp(int client)
{
	return !TF2_IsPlayerInCondition(client, TFCond_OnFire)
		&& !TF2_IsPlayerInCondition(client, TFCond_Jarated)
		&& !TF2_IsPlayerInCondition(client, TFCond_Bleeding)
		&& !TF2_IsPlayerInCondition(client, TFCond_Milked)
		&& !TF2_IsPlayerInCondition(client, TFCond_Gas);
}

bool IsSeekingTime()
{
	return GameRules_GetRoundState() == RoundState_Stalemate && !g_InSetup;
}

bool ShouldPlayerDealSelfDamage(int client)
{
	return TF2_GetClientTeam(client) == TFTeam_Hunters && IsSeekingTime();
}

void SetItemAlpha(int item, int alpha)
{
	// Hide the weapon
	SetEntityRenderMode(item, RENDER_TRANSCOLOR);
	SetEntityRenderColor(item, 255, 255, 255, alpha);
	
	// Hide extra wearables on the weapon
	if (HasEntProp(item, Prop_Send, "m_hExtraWearable"))
	{
		int extraWearable = GetEntPropEnt(item, Prop_Send, "m_hExtraWearable");
		if (extraWearable != -1)
		{
			SetEntityRenderMode(extraWearable, RENDER_TRANSCOLOR);
			SetEntityRenderColor(extraWearable, 255, 255, 255, alpha);
		}
	}
	
	// Hide extra wearables on the viewmodel
	if (HasEntProp(item, Prop_Send, "m_hExtraWearableViewModel"))
	{
		int extraWearable = GetEntPropEnt(item, Prop_Send, "m_hExtraWearableViewModel");
		if (extraWearable != -1)
		{
			SetEntityRenderMode(extraWearable, RENDER_TRANSCOLOR);
			SetEntityRenderColor(extraWearable, 255, 255, 255, alpha);
		}
	}
}

bool IsCTFBaseRocket(int entity)
{
	return HasEntProp(entity, Prop_Send, "m_iDeflected") && !IsCTFWeaponBaseGrenadeProj(entity);
}

bool IsCTFWeaponBaseGrenadeProj(int entity)
{
	return HasEntProp(entity, Prop_Send, "m_hDeflectOwner");
}

bool IsCTFBaseProjectile(int entity)
{
	return HasEntProp(entity, Prop_Data, "CTFBaseProjectileFlyThink");
}

bool IsCTFWeaponBaseGun(int entity)
{
	return HasEntProp(entity, Prop_Data, "CTFWeaponBaseGunZoomOutIn");
}

bool IsCTFWeaponBaseMelee(int entity)
{
	return HasEntProp(entity, Prop_Data, "CTFWeaponBaseMeleeSmack");
}

bool HasSingleSolidPhysicsModel(const char[] model)
{
	char physModel[PLATFORM_MAX_PATH], base[PLATFORM_MAX_PATH];
	strcopy(base, sizeof(base), model);
	SplitString(base, ".mdl", base, sizeof(base));

	Format(physModel, sizeof(physModel), "%s.phy", base);

	File file = OpenFile(physModel, "rb", true);
	if (!file)
		return false;

	// phyheader_t: int size, int id, int solidCount, long checkSum
	int size, id, solidCount;
	bool success = file.ReadInt32(size) && file.ReadInt32(id) && file.ReadInt32(solidCount);
	delete file;

	return success && solidCount == 1;
}

void SetEntitySolid(int entity, SolidType_t solid)
{
	RunScriptCode(entity, -1, -1, "self.SetSolid(%d)", solid);
}

void RunScriptCode(int entity, int activator, int caller, const char[] format, any...)
{
	if (!IsValidEntity(entity))
		return;
	
	static char buffer[1024];
	VFormat(buffer, sizeof(buffer), format, 5);
	
	SetVariantString(buffer);
	AcceptEntityInput(entity, "RunScriptCode", activator, caller);
}
