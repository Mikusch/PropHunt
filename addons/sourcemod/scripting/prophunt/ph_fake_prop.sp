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
		if (!IsClientInGame(client) || IsFakeClient(client))
			return;

		// Teammates walk through fake props on the server, so their clients must not predict them as solid, but bullets still hit them
		if (tf_avoidteammates.BoolValue && view_as<int>(team) == GetEntProp(this.index, Prop_Send, "m_iTeamNum"))
			SafeProxy_SetProp(this.index, "m_CollisionGroup", view_as<int>(COLLISION_GROUP_INTERACTIVE_DEBRIS), client);
		else
			SafeProxy_UnsetProp(this.index, "m_CollisionGroup", client);
	}

	public void UpdateTransmit(int client, TFTeam team)
	{
		if (!IsClientInGame(client) || IsFakeClient(client))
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

			if (!IsFakeClient(owner))
				SafeProxy_SetPropColor(glow, "m_glowColor", FREECAM_GLOW_COLOR, owner);
		}

		SafeProxy_SetPropBitsCallback(this.index, "m_fEffects", SafeProxyCallback_LockedPropEffects, EF_NODRAW);

		for (int client = 1; client <= MaxClients; client++)
		{
			if (IsClientInGame(client))
				this.UpdateTransmit(client, TF2_GetClientTeam(client));
		}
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

			// Don't spawn it, CTFBaseBoss::Spawn would make it an active boss and a moving NextBot
			DispatchKeyValueVector(entity, "origin", origin);
			DispatchKeyValueVector(entity, "angles", angles);
			DispatchKeyValueInt(entity, "body", GetEntProp(player.entindex, Prop_Send, "m_nBody"));
			DispatchKeyValueInt(entity, "skin", player.GetEffectiveSkin());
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

			SetEntityModel(entity, model);
			SetEntProp(entity, Prop_Send, "m_nSequence", GetEntProp(player.entindex, Prop_Send, "m_nSequence"));	// must be AFTER SetModel!

			// base_boss is always sent to every client, but hunters should only receive it nearby
			SetEdictFlags(entity, (GetEdictFlags(entity) & ~FL_EDICT_ALWAYS) | FL_EDICT_PVSCHECK);

			DHooks_HookFakeProp(entity);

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

		for (int client = 1; client <= MaxClients; client++)
		{
			if (client == owner || !IsClientInGame(client) || !IsPlayerAlive(client))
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
	if (!IsEntityClient(owner) || PHPlayer(owner).IsInFreecam())
		return Plugin_Continue;

	bool inside = client == owner ? !GetEntProp(owner, Prop_Send, "m_nForceTauntCam") : (GetEntPropEnt(client, Prop_Send, "m_hObserverTarget") == owner && GetEntProp(client, Prop_Send, "m_iObserverMode") == OBS_MODE_IN_EYE);
	if (!inside)
		return Plugin_Continue;

	value |= EF_NODRAW;
	return Plugin_Changed;
}
