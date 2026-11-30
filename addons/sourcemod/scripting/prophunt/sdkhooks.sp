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

void SDKHooks_OnEntityCreated(int entity, const char[] classname)
{
	if (entity == 0)
	{
		PSM_SDKHook(entity, SDKHook_OnTakeDamagePost, CWorld_OnTakeDamagePost);
	}
	else if (IsEntityClient(entity))
	{
		PSM_SDKHook(entity, SDKHook_OnTakeDamage, CTFPlayer_OnTakeDamage);
		PSM_SDKHook(entity, SDKHook_OnTakeDamagePost, CTFPlayer_OnTakeDamagePost);
	}
	else if (StrEqual(classname, "prop_dynamic"))
	{
		PSM_SDKHook(entity, SDKHook_SpawnPost, CDynamicProp_SpawnPost);
	}
	else if (strncmp(classname, "item_healthkit_", 15) == 0)
	{
		PSM_SDKHook(entity, SDKHook_Touch, CHealthKit_Touch);
		PSM_SDKHook(entity, SDKHook_TouchPost, CHealthKit_TouchPost);
	}
	else if (IsCTFBaseProjectile(entity) || IsCTFBaseRocket(entity))
	{
		PSM_SDKHook(entity, SDKHook_Touch, CTFProjectile_TouchPost);
	}
}

static void CWorld_OnTakeDamagePost(int victim, int attacker, int inflictor, float damage, int damagetype, int weapon, const float damageForce[3], const float damagePosition[3], int damagecustom)
{
	if (!IsEntityClient(attacker) || !ShouldPlayerDealSelfDamage(attacker))
		return;
	
	float mult = TF2Attrib_HookValueFloat(1.0, "mult_dmg", weapon);
	if (mult > 0.0)
		damage /= mult;
	
	if (damagetype & DMG_MELEE)
		damage *= ph_hunter_damage_modifier_melee.FloatValue;
	else
		damage *= ph_hunter_damage_modifier_gun.FloatValue;
	
	SDKHooks_TakeDamage(attacker, inflictor, attacker, damage, damagetype | DMG_PREVENT_PHYSICS_FORCE, weapon);
}

static Action CTFPlayer_OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3], int damagecustom)
{
	// Locked players are DAMAGE_NO to keep radius damage away, let direct damage through
	if (PHPlayer(victim).PropLockEnabled)
		SetEntProp(victim, Prop_Data, "m_takedamage", DAMAGE_YES);

	// Props can't drown!
	if (damagetype & DMG_DROWN && TF2_GetClientTeam(victim) == TFTeam_Props)
	{
		damage = 0.0;
		return Plugin_Changed;
	}
	
	return Plugin_Continue;
}

static void CTFPlayer_OnTakeDamagePost(int victim, int attacker, int inflictor, float damage, int damagetype, int weapon, const float damageForce[3], const float damagePosition[3], int damagecustom)
{
	if (PHPlayer(victim).PropLockEnabled)
		SetEntProp(victim, Prop_Data, "m_takedamage", DAMAGE_NO);
}

static void CDynamicProp_SpawnPost(int prop)
{
	if (!g_IsMapRunning)
		return;
	
	char model[PLATFORM_MAX_PATH];
	GetEntPropString(prop, Prop_Data, "m_ModelName", model, sizeof(model));
	
	// Hook the control point prop
	if (StrEqual(model, "models/props_gameplay/cap_point_base.mdl"))
	{
		SDKHook(prop, SDKHook_StartTouch, ControlPoint_StartTouch);
		
		// Create a taunt prop to outline the control point when the bonus is ready
		int glow = CreateEntityByName("tf_taunt_prop");
		if (glow != -1)
		{
			SetEntityModel(glow, model);
			
			float origin[3], angles[3];
			GetEntPropVector(prop, Prop_Data, "m_vecAbsOrigin", origin);
			GetEntPropVector(prop, Prop_Data, "m_angAbsRotation", angles);
			
			// Required for grappling hooks, otherwise players will grapple towards 0, 0, 0
			DispatchKeyValueVector(glow, "origin", origin);
			DispatchKeyValueVector(glow, "angles", angles);
			
			if (DispatchSpawn(glow))
			{
				SetEntPropEnt(glow, Prop_Data, "m_hEffectEntity", prop);
				SetEntProp(glow, Prop_Send, "m_bGlowEnabled", true);
				
				int effects = GetEntProp(glow, Prop_Send, "m_fEffects");
				SetEntProp(glow, Prop_Send, "m_fEffects", effects | EF_BONEMERGE | EF_NOSHADOW | EF_NORECEIVESHADOW);
				
				SetVariantString("!activator");
				AcceptEntityInput(glow, "SetParent", prop);
				
				SDKHook(glow, SDKHook_SetTransmit, GlowTauntProp_SetTransmit);
			}
		}
	}
}

static Action CHealthKit_Touch(int healthkit, int other)
{
	g_InHealthKitTouch = true;
	
	return Plugin_Continue;
}

static void CHealthKit_TouchPost(int healthkit, int other)
{
	g_InHealthKitTouch = false;
}

static Action ControlPoint_StartTouch(int prop, int other)
{
	if (!IsSeekingTime())
		return Plugin_Continue;
	
	// Players touching the capture area receive a health bonus
	if (IsEntityClient(other) && !PHPlayer(other).HasReceivedBonus)
	{
		if (SDKCall_CTFSpellBook_CastSelfHeal(other))
		{
			EmitGameSoundToClient(other, "Announcer.MVM_Bonus");
			CPrintToChat(other, "%s %t", PLUGIN_TAG, "PH_Bonus_Received");
			
			PHPlayer(other).HasReceivedBonus = true;
		}
	}
	
	return Plugin_Continue;
}

static Action GlowTauntProp_SetTransmit(int entity, int client)
{
	if (!IsSeekingTime())
		return Plugin_Handled;
	
	// Give the control point an outline if the bonus is available
	if (PHPlayer(client).HasReceivedBonus)
		return Plugin_Handled;
	
	return Plugin_Continue;
}

static void CTFProjectile_TouchPost(int projectile, int other)
{
	int owner = GetEntPropEnt(projectile, Prop_Send, "m_hOwnerEntity");
	if (owner == other || !IsEntityClient(owner) || !ShouldPlayerDealSelfDamage(owner))
		return;

	if (other != 0 && !IsEntityClient(other) && !IsFakeProp(other))
		return;

	// Only deal self-damage once per projectile, as it can touch several entities before being removed
	if (GetEntProp(projectile, Prop_Data, "m_iEFlags") & EFL_NO_ROTORWASH_PUSH)
		return;

	int weapon = GetEntPropEnt(projectile, Prop_Send, "m_hLauncher");
	float damage = SDKCall_CTFWeaponBaseGun_GetProjectileDamage(weapon) * ph_hunter_damage_modifier_projectile.FloatValue;
	int bitsDamageType = SDKCall_CBaseEntity_GetDamageType(weapon) | DMG_PREVENT_PHYSICS_FORCE;

	float mult = TF2Attrib_HookValueFloat(1.0, "mult_dmg", weapon);
	if (mult > 0.0)
		damage /= mult;

	SDKHooks_TakeDamage(owner, weapon, owner, damage, bitsDamageType, weapon);

	SetEntProp(projectile, Prop_Data, "m_iEFlags", GetEntProp(projectile, Prop_Data, "m_iEFlags") | EFL_NO_ROTORWASH_PUSH);
}

Action FakeProp_SetTransmit(int entity, int client)
{
	int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
	if (!IsEntityClient(owner) || GetEntProp(owner, Prop_Send, "m_nForceTauntCam"))
		return Plugin_Continue;

	if (client == owner)
		return Plugin_Handled;

	if (!IsClientSourceTV(client) && GetEntPropEnt(client, Prop_Send, "m_hObserverTarget") == owner && GetEntProp(client, Prop_Send, "m_iObserverMode") == OBS_MODE_IN_EYE)
		return Plugin_Handled;

	return Plugin_Continue;
}

Action FakeProp_OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3], int damagecustom)
{
	static bool s_inForwardedDamage;

	// base_boss must not run its own damage logic
	if (s_inForwardedDamage || !IsFakeProp(victim))
		return Plugin_Handled;

	int owner = GetEntPropEnt(victim, Prop_Send, "m_hOwnerEntity");
	if (!IsClientInGame(owner) || !IsPlayerAlive(owner) || TF2_GetClientTeam(owner) != TFTeam_Props || !PHPlayer(owner).PropLockEnabled)
		return Plugin_Handled;

	if (inflictor == -1)
		inflictor = attacker != -1 ? attacker : 0;

	// Don't bypass hooks, CTFPlayer_OnTakeDamage has to let the damage through
	s_inForwardedDamage = true;
	SDKHooks_TakeDamage(owner, inflictor, attacker, damage, damagetype, weapon, damageForce, damagePosition, false);
	s_inForwardedDamage = false;

	return Plugin_Handled;
}
