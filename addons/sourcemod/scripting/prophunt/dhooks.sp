#pragma semicolon 1
#pragma newdecls required

static DynamicHook g_CBaseEntity_TakeHealth;
static DynamicHook g_CTFPlayer_WantsLagCompensationOnEntity;
static DynamicHook g_CTFWeaponBaseGun_FireProjectile;
static DynamicHook g_CTFWeaponBaseMelee_Smack;
static DynamicHook g_CTFWeaponBaseGrenadeProj_Explode;

static float g_HealingRemainder[MAXPLAYERS + 1];

void DHooks_Init()
{
	PSM_AddDynamicDetourFromConf("CTFProjectile_GrapplingHook::HookTarget", CTFProjectile_GrapplingHook_HookTarget_Pre, .required = false);
	PSM_AddDynamicDetourFromConf("CTFPlayerShared::Heal", CTFPlayerShared_Heal_Pre, _, .required = false);
	PSM_AddDynamicDetourFromConf("CTFPistol_ScoutPrimary::Push", CTFPistol_ScoutPrimary_Push_Pre, CTFPistol_ScoutPrimary_Push_Post, .required = false);
	PSM_AddDynamicDetourFromConf("CTFMinigun::RingOfFireAttack", CTFMinigun_RingOfFireAttack_Pre, CTFMinigun_RingOfFireAttack_Post, .required = false);
	PSM_AddDynamicDetourFromConf("CTFPlayer::TeamFortress_CalculateMaxSpeed", _, CTFPlayer_TeamFortress_CalculateMaxSpeed_Post, .required = false);

	g_CBaseEntity_TakeHealth = PSM_AddDynamicHookFromConf("CBaseEntity::TakeHealth", .required = false);
	g_CTFPlayer_WantsLagCompensationOnEntity = PSM_AddDynamicHookFromConf("CTFPlayer::WantsLagCompensationOnEntity", .required = false);
	g_CTFWeaponBaseGun_FireProjectile = PSM_AddDynamicHookFromConf("CTFWeaponBaseGun::FireProjectile", .required = false);
	g_CTFWeaponBaseMelee_Smack = PSM_AddDynamicHookFromConf("CTFWeaponBaseMelee::Smack", .required = false);
	g_CTFWeaponBaseGrenadeProj_Explode = PSM_AddDynamicHookFromConf("CTFWeaponBaseGrenadeProj::Explode", .required = false);
}

void DHooks_OnEntityCreated(int entity)
{
	if (IsEntityClient(entity))
	{
		PSM_DHookEntity(g_CBaseEntity_TakeHealth, Hook_Pre, entity, CTFPlayer_TakeHealth_Pre);
		PSM_DHookEntity(g_CTFPlayer_WantsLagCompensationOnEntity, Hook_Pre, entity, CTFPlayer_WantsLagCompensationOnEntity_Pre);
	}
	else if (IsCTFWeaponBaseGun(entity))
	{
		PSM_DHookEntity(g_CTFWeaponBaseGun_FireProjectile, Hook_Post, entity, CTFWeaponBaseGun_FireProjectile_Post);
	}
	else if (IsCTFWeaponBaseMelee(entity))
	{
		PSM_DHookEntity(g_CTFWeaponBaseMelee_Smack, Hook_Pre, entity, CTFWeaponBaseMelee_Smack_Pre);
		PSM_DHookEntity(g_CTFWeaponBaseMelee_Smack, Hook_Post, entity, CTFWeaponBaseMelee_Smack_Post);
	}
	else if (IsCTFWeaponBaseGrenadeProj(entity))
	{
		PSM_DHookEntity(g_CTFWeaponBaseGrenadeProj_Explode, Hook_Pre, entity, CTFWeaponBaseGrenadeProj_Explode_Pre);
		PSM_DHookEntity(g_CTFWeaponBaseGrenadeProj_Explode, Hook_Post, entity, CTFWeaponBaseGrenadeProj_Explode_Post);
	}
}

static MRESReturn CTFProjectile_GrapplingHook_HookTarget_Pre(int projectile, DHookParam params)
{
	int owner = GetEntPropEnt(projectile, Prop_Send, "m_hOwnerEntity");
	
	if (IsEntityClient(owner) && TF2_GetClientTeam(owner) == TFTeam_Hunters)
	{
		// Don't allow hunters to hook onto props
		if (!params.IsNull(1))
		{
			int other = params.Get(1);
			if ((IsEntityClient(other) && TF2_GetClientTeam(other) == TFTeam_Props) || IsLockedProp(other) || IsDecoy(other))
				return MRES_Supercede;
		}
	}
	
	return MRES_Ignored;
}

static MRESReturn CTFPlayerShared_Heal_Pre(Address pShared, DHookParam params)
{
	int player = GetPlayerFromSharedAddress(pShared);
	
	// Reduce healing from continuous sources (except control point bonus)
	if (player != -1 && !TF2_IsPlayerInCondition(player, TFCond_HalloweenQuickHeal))
	{
		float amount = params.Get(2);
		
		params.Set(2, amount * ph_healing_modifier.FloatValue);
		return MRES_ChangedHandled;
	}
	
	return MRES_Ignored;
}

static MRESReturn CTFPistol_ScoutPrimary_Push_Pre(int weapon)
{
	SelfDamage_StartAttack(GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity"));
	return MRES_Ignored;
}

static MRESReturn CTFPistol_ScoutPrimary_Push_Post(int weapon)
{
	// The shove always deals 1 damage
	int owner = GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity");
	if (SelfDamage_EndAttack(owner) == 0)
		SelfDamage_Deal(owner, weapon, 1.0 * ph_hunter_damage_modifier_scoutprimary_push.FloatValue);

	return MRES_Ignored;
}

static MRESReturn CTFMinigun_RingOfFireAttack_Pre(int weapon, DHookParam params)
{
	// It is called on every attack of a spun up minigun and returns early until the ring is due
	float nextAttackTime = GetEntDataFloat(weapon, GetOffset("CTFMinigun::m_flNextRingOfFireAttackTime"));
	if (nextAttackTime != 0.0 && nextAttackTime <= GetGameTime())
		SelfDamage_StartAttack(GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity"));

	return MRES_Ignored;
}

static MRESReturn CTFMinigun_RingOfFireAttack_Post(int weapon, DHookParam params)
{
	int owner = GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity");
	if (SelfDamage_EndAttack(owner) == 0)
		SelfDamage_Deal(owner, weapon, float(params.Get(1)) * ph_hunter_damage_modifier_flamethrower.FloatValue);

	return MRES_Ignored;
}

static MRESReturn CTFPlayer_TeamFortress_CalculateMaxSpeed_Post(int client, DHookReturn ret)
{
	if (g_InSetup && ph_hunter_setup_freeze.BoolValue && TF2_GetClientTeam(client) == TFTeam_Hunters)
	{
		ret.Value = 1.0;
		return MRES_Supercede;
	}
	
	return MRES_Ignored;
}

static MRESReturn CTFPlayer_WantsLagCompensationOnEntity_Pre(int player, DHookReturn ret, DHookParam params)
{
	// The camera can't be hit, and a failed restore leaves it stuck in walls
	if (!PHPlayer(params.Get(1)).IsInFreecam())
		return MRES_Ignored;
	
	ret.Value = false;
	return MRES_Supercede;
}

static MRESReturn CTFPlayer_TakeHealth_Pre(int player, DHookReturn ret, DHookParam params)
{
	// CTFPlayerShared::Heal is already reduced and passes both flags
	int flags = params.Get(2);
	if (g_InHealthKitTouch || (flags & (DMG_IGNORE_MAXHEALTH | DMG_IGNORE_DEBUFFS)) == (DMG_IGNORE_MAXHEALTH | DMG_IGNORE_DEBUFFS))
		return MRES_Ignored;
	
	// Health is an integer, so keep the fraction for the next heal
	float health = params.Get(1);
	health = health * ph_healing_modifier.FloatValue + g_HealingRemainder[player];
	
	float wholeHealth = float(RoundToFloor(health));
	g_HealingRemainder[player] = health - wholeHealth;
	
	params.Set(1, wholeHealth);
	return MRES_ChangedHandled;
}

static MRESReturn CTFWeaponBaseGun_FireProjectile_Post(int weapon, DHookReturn ret, DHookParam params)
{
	int player = params.Get(1);
	int propHits = SelfDamage_EndAttack(player);
	if (propHits == -1)
		return MRES_Ignored;

	int pellets = RoundToFloor(TF2Attrib_HookValueFloat(float(GetWeaponBulletsPerShot(weapon)), "mult_bullets_per_shot", weapon));
	if (pellets > propHits)
	{
		float damage = SelfDamage_RemoveDamageBonus(weapon, SDKCall_CTFWeaponBaseGun_GetProjectileDamage(weapon));
		SelfDamage_Deal(player, weapon, damage * (pellets - propHits) * ph_hunter_damage_modifier_gun.FloatValue);
	}

	return MRES_Ignored;
}

static MRESReturn CTFWeaponBaseMelee_Smack_Pre(int weapon)
{
	SelfDamage_StartAttack(GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity"));
	return MRES_Ignored;
}

static MRESReturn CTFWeaponBaseMelee_Smack_Post(int weapon)
{
	int owner = GetEntPropEnt(weapon, Prop_Send, "m_hOwnerEntity");
	if (SelfDamage_EndAttack(owner) == 0)
		SelfDamage_Deal(owner, weapon, GetWeaponDamage(weapon) * ph_hunter_damage_modifier_melee.FloatValue);

	return MRES_Ignored;
}

static MRESReturn CTFWeaponBaseGrenadeProj_Explode_Pre(int projectile, DHookParam params)
{
	SelfDamage_StartProjectileContact(projectile);
	return MRES_Ignored;
}

static MRESReturn CTFWeaponBaseGrenadeProj_Explode_Post(int projectile, DHookParam params)
{
	// Cleavers and Sandman balls stay around after their first explosion
	SelfDamage_EndProjectileContact();
	SelfDamage_SettleProjectile(projectile);
	return MRES_Ignored;
}
