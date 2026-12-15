#pragma semicolon 1
#pragma newdecls required

methodmap CFakeProp
{
	public CFakeProp(int entity)
	{
		return view_as<CFakeProp>(entity);
	}

	property int index
	{
		public get()
		{
			return view_as<int>(this);
		}
	}

	public bool IsValid()
	{
		return IsValidEntity(this.index);
	}

	public void UpdateCollisionGroup(int client, TFTeam team)
	{
		if (!IsClientInGame(client))
			return;

		// Teammates walk through fake props on the server, so their clients must not predict them as solid, but bullets still hit them
		if (tf_avoidteammates.BoolValue && view_as<int>(team) == GetEntProp(this.index, Prop_Send, "m_iTeamNum"))
			SafeProxy_SetProp(this.index, "m_CollisionGroup", view_as<int>(COLLISION_GROUP_INTERACTIVE_DEBRIS), client);
		else
			SafeProxy_UnsetProp(this.index, "m_CollisionGroup", client);
	}

	public void UpdateTransmit(int client, TFTeam team)
	{
		if (!IsClientInGame(client))
			return;

		if (team == TFTeam_Props || team == TFTeam_Spectator)
			SafeProxy_SetTransmit(this.index, SafeProxyTransmit_ForceWithChildren, client);
		else
			SafeProxy_UnsetTransmit(this.index, client);
	}

	public void SetupLockedProp()
	{
		int owner = GetEntPropEnt(this.index, Prop_Send, "m_hOwnerEntity");

		int glow = CreateEntityByName("tf_glow");
		if (glow != -1)
		{
			float origin[3];
			GetEntPropVector(this.index, Prop_Data, "m_vecOrigin", origin);

			DispatchKeyValueVector(glow, "origin", origin);
			DispatchKeyValue(glow, "GlowColor", LOCKED_PROP_GLOW_COLOR);
			DispatchKeyValueInt(glow, "StartDisabled", true);
			SetEntPropEnt(glow, Prop_Send, "m_hTarget", this.index);
			SetEntPropEnt(glow, Prop_Send, "m_hOwnerEntity", owner);

			// A child is sent and removed along with its parent
			SetVariantString("!activator");
			AcceptEntityInput(glow, "SetParent", this.index);
			SetEdictFlags(glow, (GetEdictFlags(glow) & ~(FL_EDICT_ALWAYS | FL_EDICT_DONTSEND)) | FL_EDICT_PVSCHECK);

			SafeProxy_SetPropCallback(glow, "m_bDisabled", SafeProxyCallback_LockedPropGlowDisabled);
			SafeProxy_SetPropColor(glow, "m_glowColor", FREECAM_GLOW_COLOR, owner);
		}

		SafeProxy_SetPropBitsCallback(this.index, "m_fEffects", SafeProxyCallback_LockedPropEffects, EF_NODRAW);
		PSM_SDKHook(this.index, SDKHook_OnTakeDamage, LockedProp_OnTakeDamage);

		for (int client = 1; client <= MaxClients; client++)
		{
			if (IsClientInGame(client))
				this.UpdateTransmit(client, TF2_GetClientTeam(client));
		}
	}

	public void SetupDecoy()
	{
		g_Decoys.Push(EntIndexToEntRef(this.index));
		PSM_SDKHook(this.index, SDKHook_OnTakeDamage, Decoy_OnTakeDamage);
	}

	public static CFakeProp CreateFromPlayer(PHPlayer player)
	{
		float origin[3], angles[3];
		GetClientAbsOrigin(player.entindex, origin);
		GetEntPropVector(player.entindex, Prop_Data, "m_angRotation", angles);
		angles[2] = 0.0;

		char model[PLATFORM_MAX_PATH];
		player.GetEffectiveModelName(model, sizeof(model));

		PropConfig config;
		if (GetConfigByModel(model, config))
		{
			AddVectors(origin, config.offset, origin);

			if (GetVectorLength(config.rotation, true) != 0.0)
				angles = config.rotation;
		}

		SolidType_t solid = HasSingleSolidPhysicsModel(model) ? SOLID_VPHYSICS : SOLID_BBOX;

		CFakeProp prop = CFakeProp(CreateEntityByName("base_boss"));
		if (prop.IsValid())
		{
			int entity = prop.index;

			// Don't spawn it, CTFBaseBoss::Spawn would make it an active boss
			DispatchKeyValueVector(entity, "origin", origin);
			DispatchKeyValueVector(entity, "angles", angles);
			DispatchKeyValueInt(entity, "body", GetEntProp(player.entindex, Prop_Send, "m_nBody"));
			DispatchKeyValueInt(entity, "skin", GetEntitySkin(player.entindex));
			DispatchKeyValueInt(entity, "solid", view_as<int>(solid));
			DispatchKeyValueInt(entity, "disableshadows", 1);
			DispatchKeyValueFloat(entity, "playbackrate", GetEntPropFloat(player.entindex, Prop_Send, "m_flPlaybackRate"));
			DispatchKeyValueFloat(entity, "cycle", GetEntPropFloat(player.entindex, Prop_Send, "m_flCycle"));
			DispatchKeyValueFloat(entity, "modelscale", GetEntPropFloat(player.entindex, Prop_Send, "m_flModelScale"));
			SetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity", player.entindex);
			SetEntProp(entity, Prop_Send, "m_iTeamNum", GetClientTeam(player.entindex));
			SetEntProp(entity, Prop_Data, "m_bloodColor", DONT_BLEED);
			SetEntProp(entity, Prop_Data, "m_takedamage", DAMAGE_EVENTS_ONLY);
			SetEntProp(entity, Prop_Data, "m_iMaxHealth", player.GetMaxHealth());
			SetEntProp(entity, Prop_Data, "m_iHealth", player.GetMaxHealth());
			SetEntityFlags(entity, GetEntityFlags(entity) | FL_NOTARGET);

			// Flames and grenades ignore entities in COLLISION_GROUP_NONE, so treat it like a player
			SetEntityCollisionGroup(entity, view_as<int>(COLLISION_GROUP_PLAYER));

			// SetModel resets the sequence
			SetEntityModel(entity, model);
			SetEntProp(entity, Prop_Send, "m_nSequence", GetEntProp(player.entindex, Prop_Send, "m_nSequence"));

			// base_boss is always sent to every client, but hunters should only receive it nearby
			SetEdictFlags(entity, (GetEdictFlags(entity) & ~FL_EDICT_ALWAYS) | FL_EDICT_PVSCHECK);

			PSM_SDKHook(entity, SDKHook_ShouldCollide, CFakeProp_ShouldCollide);
			PSM_SDKHook(entity, SDKHook_TraceAttack, CFakeProp_TraceAttack);

			for (int client = 1; client <= MaxClients; client++)
			{
				if (IsClientInGame(client))
					prop.UpdateCollisionGroup(client, TF2_GetClientTeam(client));
			}
		}

		return prop;
	}

	public bool IsObstructed()
	{
		int owner = GetEntPropEnt(this.index, Prop_Send, "m_hOwnerEntity");
		int team = GetEntProp(this.index, Prop_Send, "m_iTeamNum");

		for (int client = 1; client <= MaxClients; client++)
		{
			if (client == owner || !IsClientInGame(client) || !IsPlayerAlive(client))
				continue;

			if (tf_avoidteammates.BoolValue && GetClientTeam(client) == team)
				continue;

			float origin[3], mins[3], maxs[3];
			PHPlayer(client).GetBodyOrigin(origin);
			GetClientMins(client, mins);
			GetClientMaxs(client, maxs);

			TR_ClipRayHullToEntity(origin, origin, mins, maxs, MASK_PLAYERSOLID, this.index);
			if (TR_DidHit())
				return true;
		}

		return false;
	}

	public void Destroy()
	{
		// RemoveEntity is deferred to the end of the frame
		SetEntProp(this.index, Prop_Data, "m_takedamage", DAMAGE_NO);
		SetEntitySolid(this.index, SOLID_NONE);

		RemoveEntity(this.index);
	}
}

static Action SafeProxyCallback_LockedPropGlowDisabled(int glow, const char[] prop, int &value, int client, int element)
{
	int owner = GetEntPropEnt(glow, Prop_Send, "m_hOwnerEntity");
	if (!IsEntityClient(owner))
		return Plugin_Continue;

	TFTeam team = TF2_GetClientTeam(client);
	value = view_as<int>(client == owner ? !PHPlayer(owner).IsInFreecam() : (team != TFTeam_Props && team != TFTeam_Spectator));
	return Plugin_Changed;
}

static Action SafeProxyCallback_LockedPropEffects(int entity, const char[] prop, int &value, int client, int element)
{
	int owner = GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity");
	if (!IsEntityClient(owner))
		return Plugin_Continue;

	// In-eye observers stay inside the body while its owner flies the camera
	bool inside = client == owner ? !PHPlayer(owner).IsInFreecam() && !GetEntProp(owner, Prop_Send, "m_nForceTauntCam") : (GetEntPropEnt(client, Prop_Send, "m_hObserverTarget") == owner && GetEntProp(client, Prop_Send, "m_iObserverMode") == OBS_MODE_IN_EYE);
	if (!inside)
		return Plugin_Continue;

	value |= EF_NODRAW;
	return Plugin_Changed;
}

bool IsLockedProp(int entity)
{
	if (entity <= MaxClients || !IsValidEntity(entity))
		return false;

	int owner = GetEntPropEnt(entity, Prop_Data, "m_hOwnerEntity");
	return IsEntityClient(owner) && PHPlayer(owner).LockedProp.index == entity;
}

bool IsDecoy(int entity)
{
	if (entity <= MaxClients || !IsValidEntity(entity))
		return false;

	return g_Decoys.FindValue(EntIndexToEntRef(entity)) != -1;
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

static bool CFakeProp_ShouldCollide(int entity, int collisionGroup, int contentsMask, bool originalResult)
{
	if (collisionGroup == view_as<int>(COLLISION_GROUP_PLAYER_MOVEMENT) && tf_avoidteammates.BoolValue)
	{
		int teamContents = GetEntProp(entity, Prop_Send, "m_iTeamNum") == view_as<int>(TFTeam_Red) ? CONTENTS_TEAM1 : CONTENTS_TEAM2;
		if (!(contentsMask & teamContents))
			return false;
	}

	return originalResult;
}

static Action CFakeProp_TraceAttack(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &ammotype, int hitbox, int hitgroup)
{
	SelfDamage_OnTraceAttack(victim, attacker);
	return Plugin_Continue;
}

static Action LockedProp_OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3], int damagecustom)
{
	static bool s_inForwardedDamage;

	// base_boss must not run its own damage logic
	if (s_inForwardedDamage || !IsLockedProp(victim))
		return Plugin_Handled;

	int owner = GetEntPropEnt(victim, Prop_Send, "m_hOwnerEntity");
	if (!IsClientInGame(owner) || !IsPlayerAlive(owner) || TF2_GetClientTeam(owner) != TFTeam_Props || !PHPlayer(owner).PropLockEnabled)
		return Plugin_Handled;

	DispatchPropBleedEffect(victim, attacker, inflictor, damage, damagetype, damagePosition);

	if (inflictor == -1)
		inflictor = attacker != -1 ? attacker : 0;

	// Don't bypass hooks, CTFPlayer_OnTakeDamage has to let the damage through
	s_inForwardedDamage = true;
	SDKHooks_TakeDamage(owner, inflictor, attacker, damage, damagetype, weapon, damageForce, damagePosition, false);
	s_inForwardedDamage = false;

	return Plugin_Handled;
}

static Action Decoy_OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3], int damagecustom)
{
	// base_boss must not run its own damage logic
	if (!IsDecoy(victim) || !IsHunterAttack(attacker))
		return Plugin_Handled;

	SelfDamage_OnPropDamaged(attacker, inflictor, weapon);

	int amount = RoundToFloor(damage);
	if (amount <= 0)
		return Plugin_Handled;

	DispatchPropBleedEffect(victim, attacker, inflictor, damage, damagetype, damagePosition);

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
	{
		PrintHintText(owner, "%t", "PH_Decoy_Destroyed");
		Forward_OnDecoyDestroyed(owner, attacker);
	}

	DispatchPropBreakEffect(decoy);

	float center[3];
	SDKCall_CBaseEntity_WorldSpaceCenter(decoy, center);

	EmitGameSoundToAll(DECOY_BREAK_SOUND, SOUND_FROM_WORLD, .origin = center);
	TE_TFParticleEffect(DECOY_BREAK_PARTICLE, center);

	if (ph_prop_decoy_stun_duration.FloatValue > 0.0 && GameRules_GetRoundState() == RoundState_Stalemate)
		TF2_StunPlayer(attacker, ph_prop_decoy_stun_duration.FloatValue, 0.0, TF_STUNFLAGS_LOSERSTATE);

	CFakeProp(decoy).Destroy();
}
