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
	if (IsEntityClient(entity))
	{
		PSM_SDKHook(entity, SDKHook_OnTakeDamage, CTFPlayer_OnTakeDamage);
		PSM_SDKHook(entity, SDKHook_OnTakeDamagePost, CTFPlayer_OnTakeDamagePost);
		PSM_SDKHook(entity, SDKHook_TraceAttack, CTFPlayer_TraceAttack);
		PSM_SDKHook(entity, SDKHook_WeaponSwitchPost, CTFPlayer_WeaponSwitchPost);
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
	else if (IsCTFBaseProjectile(entity) || IsCTFBaseRocket(entity) || IsCTFWeaponBaseGrenadeProj(entity))
	{
		PSM_SDKHook(entity, SDKHook_SpawnPost, CTFProjectile_SpawnPost);
		PSM_SDKHook(entity, SDKHook_Touch, CTFProjectile_Touch);
		PSM_SDKHook(entity, SDKHook_TouchPost, CTFProjectile_TouchPost);
	}
}

static Action CTFPlayer_OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3], int damagecustom)
{
	if (IsProp(victim))
		SelfDamage_OnPropDamaged(attacker, inflictor, weapon);

	// Locked players are DAMAGE_NO to keep radius damage away, let direct damage through
	if (PHPlayer(victim).PropLockEnabled)
		SetEntProp(victim, Prop_Data, "m_takedamage", DAMAGE_YES);

	// Damage falloff and the ragdoll depend on where the player is
	if (PHPlayer(victim).IsInFreecam())
		PHPlayer(victim).ReturnToBody();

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

static Action CTFPlayer_TraceAttack(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &ammotype, int hitbox, int hitgroup)
{
	SelfDamage_OnTraceAttack(victim, attacker);
	return Plugin_Continue;
}

static void CTFPlayer_WeaponSwitchPost(int client, int weapon)
{
	if (PHPlayer(client).IsLastProp && weapon != -1)
		SetEntProp(weapon, Prop_Send, "m_fEffects", GetEntProp(weapon, Prop_Send, "m_fEffects") | EF_NODRAW);
}

static void CDynamicProp_SpawnPost(int prop)
{
	if (!g_IsMapRunning)
		return;
	
	char model[PLATFORM_MAX_PATH];
	GetEntPropString(prop, Prop_Data, "m_ModelName", model, sizeof(model));
	
	// Hook the control point prop
	if (StrEqual(model, CONTROL_POINT_MODEL))
	{
		PSM_SDKHook(prop, SDKHook_StartTouch, ControlPoint_StartTouch);
		
		// Outline the control point when the bonus is ready
		int glow = CreateEntityByName("tf_glow");
		if (glow != -1)
		{
			DispatchKeyValue(glow, "GlowColor", CONTROL_POINT_GLOW_COLOR);
			DispatchKeyValueInt(glow, "StartDisabled", !IsSeekingTime());

			SetEntPropEnt(glow, Prop_Send, "m_hTarget", prop);
			SetEdictFlags(glow, GetEdictFlags(glow) | FL_EDICT_ALWAYS);

			SafeProxy_SetTransmit(prop, SafeProxyTransmit_Force);

			for (int client = 1; client <= MaxClients; client++)
			{
				UpdateControlPointGlow(glow, client);
			}
		}
	}
}

static bool IsControlPointGlow(int glow)
{
	int target = GetEntPropEnt(glow, Prop_Send, "m_hTarget");
	if (target == -1)
		return false;

	char model[PLATFORM_MAX_PATH];
	GetEntPropString(target, Prop_Data, "m_ModelName", model, sizeof(model));
	return StrEqual(model, CONTROL_POINT_MODEL);
}

static void UpdateControlPointGlow(int glow, int client)
{
	if (!IsClientInGame(client) || IsFakeClient(client))
		return;

	// Hide the outline from players who already received the bonus
	if (PHPlayer(client).HasReceivedBonus)
		SafeProxy_SetProp(glow, "m_bDisabled", true, client);
	else
		SafeProxy_UnsetProp(glow, "m_bDisabled", client);
}

void SDKHooks_UpdateControlPointGlows(int client)
{
	int glow = -1;
	while ((glow = FindEntityByClassname(glow, "tf_glow")) != -1)
	{
		if (IsControlPointGlow(glow))
			UpdateControlPointGlow(glow, client);
	}
}

void SDKHooks_SetControlPointGlowsEnabled(bool enabled)
{
	int glow = -1;
	while ((glow = FindEntityByClassname(glow, "tf_glow")) != -1)
	{
		if (IsControlPointGlow(glow))
			AcceptEntityInput(glow, enabled ? "Enable" : "Disable");
	}
}

void SDKHooks_RemoveControlPointGlows()
{
	int glow = -1;
	while ((glow = FindEntityByClassname(glow, "tf_glow")) != -1)
	{
		if (IsControlPointGlow(glow))
			RemoveEntity(glow);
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

static void CTFProjectile_SpawnPost(int projectile)
{
	SelfDamage_TrackProjectile(projectile);
}

static Action CTFProjectile_Touch(int projectile, int other)
{
	SelfDamage_StartProjectileContact(projectile);

	// Touching a fake prop is a hit, since balls, jars and cleavers only affect players, but pipes can bounce off
	if ((IsFakeProp(other) || IsDecoy(other)) && !FClassnameIs(projectile, "tf_projectile_pipe") && !FClassnameIs(projectile, "tf_projectile_pipe_remote"))
		SelfDamage_MarkProjectileHit(projectile);

	return Plugin_Continue;
}

static void CTFProjectile_TouchPost(int projectile, int other)
{
	SelfDamage_EndProjectileContact();

	if (other == 0 && !IsCTFWeaponBaseGrenadeProj(projectile))
		SelfDamage_SettleProjectile(projectile);
}

Action FakeProp_SetTransmit(int entity, int client)
{
	int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
	if (!IsEntityClient(owner) || PHPlayer(owner).IsInFreecam())
		return Plugin_Continue;

	if (client == owner)
		return GetEntProp(owner, Prop_Send, "m_nForceTauntCam") ? Plugin_Continue : Plugin_Handled;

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

Action FakeProp_TraceAttack(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &ammotype, int hitbox, int hitgroup)
{
	SelfDamage_OnTraceAttack(victim, attacker);
	return Plugin_Continue;
}

Action Decoy_OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3], int damagecustom)
{
	// base_boss must not run its own damage logic
	if (!IsDecoy(victim) || !IsEntityClient(attacker) || TF2_GetClientTeam(attacker) != TFTeam_Hunters || GameRules_GetProp("m_bTruceActive"))
		return Plugin_Handled;

	SelfDamage_OnPropDamaged(attacker, inflictor, weapon);

	int amount = RoundToFloor(damage);
	if (amount <= 0)
		return Plugin_Handled;

	int health = GetEntProp(victim, Prop_Data, "m_iHealth") - amount;
	SetEntProp(victim, Prop_Data, "m_iHealth", health);

	// Show damage numbers and hit sounds like on a real prop
	Event event = CreateEvent("npc_hurt");
	if (event)
	{
		event.SetInt("entindex", victim);
		event.SetInt("health", Max(health, 0));
		event.SetInt("damageamount", amount);
		event.SetBool("crit", (damagetype & DMG_CRIT) != 0);
		event.SetInt("attacker_player", GetClientUserId(attacker));
		event.Fire();
	}

	if (health <= 0)
		BreakDecoy(victim, attacker);

	return Plugin_Handled;
}

static void BreakDecoy(int decoy, int attacker)
{
	// Remove it right away, more damage can arrive in the same frame
	int index = g_Decoys.FindValue(EntIndexToEntRef(decoy));
	if (index != -1)
		g_Decoys.Erase(index);

	int owner = GetEntPropEnt(decoy, Prop_Send, "m_hOwnerEntity");
	if (IsEntityClient(owner) && IsClientInGame(owner))
		PrintHintText(owner, "%t", "PH_Decoy_Destroyed");

	float center[3];
	SDKCall_CBaseEntity_WorldSpaceCenter(decoy, center);

	EmitGameSoundToAll(DECOY_BREAK_SOUND, SOUND_FROM_WORLD, .origin = center);
	TE_TFParticleEffect(DECOY_BREAK_PARTICLE, center);

	if (ph_prop_decoy_stun_duration.FloatValue > 0.0)
		TF2_StunPlayer(attacker, ph_prop_decoy_stun_duration.FloatValue, 1.0, TF_STUNFLAGS_LOSERSTATE);

	CFakeProp(decoy).Destroy();
}
