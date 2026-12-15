#pragma semicolon 1
#pragma newdecls required

static ArrayList g_ControlPointGlows;

void SDKHooks_Init()
{
	g_ControlPointGlows = new ArrayList();
}

void SDKHooks_OnEntityCreated(int entity, const char[] classname)
{
	if (IsEntityClient(entity))
	{
		PSM_SDKHook(entity, SDKHook_Spawn, CTFPlayer_Spawn);
		PSM_SDKHook(entity, SDKHook_SpawnPost, CTFPlayer_SpawnPost);
		PSM_SDKHook(entity, SDKHook_OnTakeDamage, CTFPlayer_OnTakeDamage);
		PSM_SDKHook(entity, SDKHook_OnTakeDamagePost, CTFPlayer_OnTakeDamagePost);
		PSM_SDKHook(entity, SDKHook_TraceAttack, CTFPlayer_TraceAttack);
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

static Action CTFPlayer_Spawn(int player)
{
	// Spawn sets the health before it removes custom attributes
	ClearCustomModel(player);
	
	if (TF2_GetClientTeam(player) == TFTeam_Props)
		TF2_SetPlayerClass(player, TFClass_Scout, _, false);
	
	return Plugin_Continue;
}

static void CTFPlayer_SpawnPost(int player)
{
	TFTeam team = TF2_GetClientTeam(player);
	
	if (team == TFTeam_Props)
	{
		SetEntProp(player, Prop_Send, "m_bDrawViewmodel", false);
		
		SetVariantInt(PHPlayer(player).InForcedTauntCam);
		AcceptEntityInput(player, "SetForcedTauntCam");
		
		TF2_AddCondition(player, TFCond_SpawnOutline);
		
		if (ph_prop_afterburn_immune.BoolValue)
			TF2_AddCondition(player, TFCond_AfterburnImmune);
	}
	else if (team == TFTeam_Hunters && g_InSetup && ph_hunter_setup_freeze.BoolValue)
	{
		TF2Attrib_AddCustomPlayerAttribute(player, "no_attack", 1.0);
	}
}

static Action CTFPlayer_OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype, int &weapon, float damageForce[3], float damagePosition[3], int damagecustom)
{
	if (IsProp(victim))
	{
		SelfDamage_OnPropDamaged(attacker, inflictor, weapon);

		// Locked props bleed from their fake prop, which passes the damage on
		if (!PHPlayer(victim).PropLockEnabled && GetEntProp(victim, Prop_Data, "m_bloodColor") == DONT_BLEED)
			DispatchPropBleedEffect(victim, attacker, inflictor, damage, damagetype, damagePosition);
	}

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

static void CDynamicProp_SpawnPost(int prop)
{
	if (!g_IsMapRunning)
		return;
	
	char model[PLATFORM_MAX_PATH];
	GetEntPropString(prop, Prop_Data, "m_ModelName", model, sizeof(model));
	
	if (!StrEqual(model, CONTROL_POINT_MODEL))
		return;
	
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
		
		// Glows of the last round were removed with the map reset
		for (int i = g_ControlPointGlows.Length - 1; i >= 0; i--)
		{
			if (EntRefToEntIndex(g_ControlPointGlows.Get(i)) == -1)
				g_ControlPointGlows.Erase(i);
		}
		
		g_ControlPointGlows.Push(EntIndexToEntRef(glow));
	}
}

void SDKHooks_SetControlPointGlowsEnabled(bool enabled)
{
	for (int i = 0; i < g_ControlPointGlows.Length; i++)
	{
		int glow = EntRefToEntIndex(g_ControlPointGlows.Get(i));
		if (glow != -1)
			AcceptEntityInput(glow, enabled ? "Enable" : "Disable");
	}
}

void SDKHooks_ShowControlPointGlowsToAll()
{
	for (int i = 0; i < g_ControlPointGlows.Length; i++)
	{
		int glow = EntRefToEntIndex(g_ControlPointGlows.Get(i));
		if (glow != -1)
			SafeProxy_ClearProps(glow);
	}
}

static void HideControlPointGlows(int client)
{
	for (int i = 0; i < g_ControlPointGlows.Length; i++)
	{
		int glow = EntRefToEntIndex(g_ControlPointGlows.Get(i));
		if (glow != -1)
			SafeProxy_SetProp(glow, "m_bDisabled", true, client);
	}
}

void SDKHooks_RemoveControlPointGlows()
{
	for (int i = 0; i < g_ControlPointGlows.Length; i++)
	{
		int glow = EntRefToEntIndex(g_ControlPointGlows.Get(i));
		if (glow == -1)
			continue;
		
		int target = GetEntPropEnt(glow, Prop_Send, "m_hTarget");
		if (target != -1)
			SafeProxy_UnsetTransmit(target);
		
		RemoveEntity(glow);
	}
	
	g_ControlPointGlows.Clear();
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
			HideControlPointGlows(other);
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
	if ((IsLockedProp(other) || IsDecoy(other)) && !FClassnameIs(projectile, "tf_projectile_pipe") && !FClassnameIs(projectile, "tf_projectile_pipe_remote"))
		SelfDamage_MarkProjectileHit(projectile);

	return Plugin_Continue;
}

static void CTFProjectile_TouchPost(int projectile, int other)
{
	SelfDamage_EndProjectileContact();

	if (other == 0 && !IsCTFWeaponBaseGrenadeProj(projectile))
		SelfDamage_SettleProjectile(projectile);
}
