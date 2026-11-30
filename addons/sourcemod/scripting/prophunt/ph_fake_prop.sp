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

			// base_boss is always sent to every client, which skips SetTransmit hooks
			SetEdictFlags(entity, (GetEdictFlags(entity) & ~FL_EDICT_ALWAYS) | FL_EDICT_PVSCHECK);

			PSM_SDKHook(entity, SDKHook_OnTakeDamage, FakeProp_OnTakeDamage);
			PSM_SDKHook(entity, SDKHook_TraceAttack, FakeProp_TraceAttack);
			PSM_SDKHook(entity, SDKHook_SetTransmit, FakeProp_SetTransmit);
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
			GetClientAbsOrigin(client, origin);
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
