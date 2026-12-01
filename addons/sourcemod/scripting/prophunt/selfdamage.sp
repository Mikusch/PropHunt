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

// Flames burn the same entity every 0.075 seconds at most, so a hit counts for a bit longer
#define FLAME_HIT_TIME	(0.075 * 2.5)

enum struct ProjectileData
{
	int ref;
	int owner;	// User ID, grenades clear their owner entity after they spawn
	bool hitProp;
}

static int g_AttackOwner;
static int g_AttackPropHits;
static bool g_AttackDamagedProp;
static int g_ContactProjectile;	// Entity reference, rockets may be removed before their post hook

static ArrayList g_Projectiles;

static float g_FlameTickTime[MAXPLAYERS + 1];
static float g_FlameHitTime[MAXPLAYERS + 1];
static float g_FlameSelfDamage[MAXPLAYERS + 1];

void SelfDamage_Init()
{
	g_Projectiles = new ArrayList(sizeof(ProjectileData));

	PSM_AddPluginStateChangedHook(SelfDamage_OnPluginStateChanged);
	PSM_AddTempEntHook("Fire Bullets", TempEnt_FireBullets);
	PSM_AddUserMessageHook(GetUserMessageId("PlayerJarated"), UserMsg_PlayerJarated);
}

void SelfDamage_Deal(int client, int weapon, float damage, int inflictor = -1)
{
	if (inflictor == -1)
		inflictor = IsValidEntity(weapon) ? weapon : 0;

	SDKHooks_TakeDamage(client, inflictor, client, damage, DMG_GENERIC | DMG_PREVENT_PHYSICS_FORCE);
}

float SelfDamage_RemoveDamageBonus(int weapon, float damage)
{
	float mult = TF2Attrib_HookValueFloat(1.0, "mult_dmg", weapon);
	return mult > 0.0 ? damage / mult : damage;
}

void SelfDamage_StartAttack(int client)
{
	g_AttackOwner = IsEntityClient(client) && ShouldPlayerDealSelfDamage(client) ? client : 0;
	g_AttackPropHits = 0;
	g_AttackDamagedProp = false;
}

int SelfDamage_EndAttack(int client)
{
	int propHits = g_AttackOwner != 0 && g_AttackOwner == client ? g_AttackPropHits : -1;

	// Splash like the Caber explosion reaches props without a trace attack
	if (propHits == 0 && g_AttackDamagedProp)
		propHits = 1;

	g_AttackOwner = 0;
	return propHits;
}

void SelfDamage_OnTraceAttack(int victim, int attacker)
{
	if (attacker != 0 && attacker == g_AttackOwner && IsProp(victim))
		g_AttackPropHits++;
}

void SelfDamage_TrackProjectile(int projectile)
{
	int owner = GetEntPropEnt(projectile, Prop_Data, "m_hOwnerEntity");
	if (!IsEntityClient(owner) || !ShouldPlayerDealSelfDamage(owner) || FindProjectile(projectile) != -1)
		return;

	ProjectileData data;
	data.ref = EntIndexToEntRef(projectile);
	data.owner = GetClientUserId(owner);
	g_Projectiles.PushArray(data);
}

void SelfDamage_MarkProjectileHit(int projectile)
{
	int index = FindProjectile(projectile);
	if (index != -1)
		g_Projectiles.Set(index, true, ProjectileData::hitProp);
}

void SelfDamage_SettleProjectile(int projectile)
{
	int index = FindProjectile(projectile);
	if (index == -1)
		return;

	ProjectileData data;
	g_Projectiles.GetArray(index, data);
	g_Projectiles.Erase(index);

	if (data.hitProp)
		return;

	int owner = GetClientOfUserId(data.owner);
	if (owner == 0 || !IsPlayerAlive(owner) || !ShouldPlayerDealSelfDamage(owner))
		return;

	float damage = SDKCall_CBaseEntity_GetDamage(projectile);
	int launcher = GetEntPropEnt(projectile, Prop_Send, "m_hLauncher");
	if (launcher != -1 && IsCTFWeaponBaseGun(launcher))
	{
		// Jars and grappling hooks have no real damage of their own
		if (damage <= 1.0)
			damage = SDKCall_CTFWeaponBaseGun_GetProjectileDamage(launcher);

		damage = SelfDamage_RemoveDamageBonus(launcher, damage);
	}

	SelfDamage_Deal(owner, launcher, damage * ph_hunter_damage_modifier_projectile.FloatValue, projectile);
}

void SelfDamage_OnClientDisconnect(int client)
{
	// The projectiles of a leaving player are removed while they are still alive
	int userid = GetClientUserId(client);
	int index;
	while ((index = g_Projectiles.FindValue(userid, ProjectileData::owner)) != -1)
		g_Projectiles.Erase(index);
}

void SelfDamage_StartProjectileContact(int projectile)
{
	g_ContactProjectile = EntIndexToEntRef(projectile);
}

void SelfDamage_EndProjectileContact()
{
	g_ContactProjectile = 0;
}

void SelfDamage_OnPropDamaged(int attacker, int inflictor, int weapon)
{
	if (attacker != 0 && attacker == g_AttackOwner)
		g_AttackDamagedProp = true;

	SelfDamage_MarkProjectileHit(inflictor);

	// Cleavers, nails and Sandman balls use their launcher as the inflictor
	SelfDamage_MarkProjectileHit(EntRefToEntIndex(g_ContactProjectile));

	// Flames use the flamethrower as the inflictor, afterburn uses the player
	if (IsEntityClient(attacker) && inflictor > MaxClients && inflictor == weapon)
		g_FlameHitTime[attacker] = GetGameTime();
}

void SelfDamage_OnFlameThrowerFire(int client, int weapon)
{
	float time = GetGameTime();
	float delay = GetWeaponTimeFireDelay(weapon);

	// Charge for the time since the last tick, which is shorter than the fire delay
	float interval = time - g_FlameTickTime[client];
	if (interval < 0.0 || interval > delay)
		interval = delay;

	g_FlameTickTime[client] = time;

	float sinceHit = time - g_FlameHitTime[client];
	if (sinceHit >= 0.0 && sinceHit < FLAME_HIT_TIME)
		return;

	// Damage is rounded on each hit, so collect it until there is a whole point to deal
	g_FlameSelfDamage[client] += GetWeaponDamage(weapon) * interval * ph_hunter_damage_modifier_flamethrower.FloatValue;

	float damage = float(RoundToFloor(g_FlameSelfDamage[client]));
	if (damage >= 1.0)
	{
		g_FlameSelfDamage[client] -= damage;
		SelfDamage_Deal(client, weapon, damage);
	}
}

static void SelfDamage_OnPluginStateChanged(bool enabled)
{
	g_Projectiles.Clear();
}

static int FindProjectile(int entity)
{
	return entity > 0 ? g_Projectiles.FindValue(EntIndexToEntRef(entity), ProjectileData::ref) : -1;
}

static Action TempEnt_FireBullets(const char[] te_name, const int[] players, int numClients, float delay)
{
	// Sent by FX_FireBullets right before it fires the pellets
	SelfDamage_StartAttack(TE_ReadNum("m_iPlayer") + 1);
	return Plugin_Continue;
}

static Action UserMsg_PlayerJarated(UserMsg msg_id, BfRead msg, const int[] players, int playersNum, bool reliable, bool init)
{
	// Jars only apply conditions, JarExplode sends this for each player it affected
	msg.ReadByte();
	if (IsProp(msg.ReadByte()))
		SelfDamage_MarkProjectileHit(EntRefToEntIndex(g_ContactProjectile));

	return Plugin_Continue;
}
