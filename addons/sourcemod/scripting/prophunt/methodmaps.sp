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

static PHPropType g_aPlayerStatsPropType[MAXPLAYERS + 1];
static int g_aPlayerStatsPropIndex[MAXPLAYERS + 1];
static int g_aPlayerStatsOldMaxHealth[MAXPLAYERS + 1];
static bool g_aPlayerStatsPropLockEnabled[MAXPLAYERS + 1];
static bool g_aPlayerStatsInForcedTauntCam[MAXPLAYERS + 1];
static bool g_aPlayerStatsHasReceivedBonus[MAXPLAYERS + 1];
static bool g_aPlayerStatsWasPropThisRound[MAXPLAYERS + 1];
static float g_aPlayerStatsNextTauntTime[MAXPLAYERS + 1];
static float g_aPlayerStatsNextDecoyTime[MAXPLAYERS + 1];
static float g_aPlayerStatsLockOrigin[MAXPLAYERS + 1][3];

methodmap PHPlayer
{
	public PHPlayer(int client)
	{
		return view_as<PHPlayer>(client);
	}
	
	property int entindex
	{
		public get()
		{
			return view_as<int>(this);
		}
	}
	
	property PHPropType PropType
	{
		public get()
		{
			return g_aPlayerStatsPropType[this.entindex];
		}
		public set(PHPropType type)
		{
			g_aPlayerStatsPropType[this.entindex] = type;
		}
	}
	
	property int PropIndex
	{
		public get()
		{
			return g_aPlayerStatsPropIndex[this.entindex];
		}
		public set(int index)
		{
			g_aPlayerStatsPropIndex[this.entindex] = index;
		}
	}
	
	property int OldMaxHealth
	{
		public get()
		{
			return g_aPlayerStatsOldMaxHealth[this.entindex];
		}
		public set(int health)
		{
			g_aPlayerStatsOldMaxHealth[this.entindex] = health;
		}
	}
	
	property bool PropLockEnabled
	{
		public get()
		{
			return g_aPlayerStatsPropLockEnabled[this.entindex];
		}
		public set(bool enabled)
		{
			g_aPlayerStatsPropLockEnabled[this.entindex] = enabled;
		}
	}
	
	property bool InForcedTauntCam
	{
		public get()
		{
			return g_aPlayerStatsInForcedTauntCam[this.entindex];
		}
		public set(bool inForcedTauntCam)
		{
			g_aPlayerStatsInForcedTauntCam[this.entindex] = inForcedTauntCam;
		}
	}
	
	property bool HasReceivedBonus
	{
		public get()
		{
			return g_aPlayerStatsHasReceivedBonus[this.entindex];
		}
		public set(bool hasReceivedBonus)
		{
			g_aPlayerStatsHasReceivedBonus[this.entindex] = hasReceivedBonus;
			SDKHooks_UpdateControlPointGlows(this.entindex);
		}
	}
	
	property bool WasPropThisRound
	{
		public get()
		{
			return g_aPlayerStatsWasPropThisRound[this.entindex];
		}
		public set(bool wasPropThisRound)
		{
			g_aPlayerStatsWasPropThisRound[this.entindex] = wasPropThisRound;
		}
	}
	
	property float NextTauntTime
	{
		public get()
		{
			return g_aPlayerStatsNextTauntTime[this.entindex];
		}
		public set(float time)
		{
			g_aPlayerStatsNextTauntTime[this.entindex] = time;
		}
	}
	
	property float NextDecoyTime
	{
		public get()
		{
			return g_aPlayerStatsNextDecoyTime[this.entindex];
		}
		public set(float time)
		{
			g_aPlayerStatsNextDecoyTime[this.entindex] = time;
		}
	}

	public int GetEffectiveSkin()
	{
		return GetEntProp(this.entindex, Prop_Send, "m_bForcedSkin") ? GetEntProp(this.entindex, Prop_Send, "m_nForcedSkin") : GetEntProp(this.entindex, Prop_Send, "m_nSkin");
	}
	
	public int GetMaxHealth()
	{
		return GetPlayerMaxHealth(this.entindex);
	}

	public bool IsInFreecam()
	{
		return this.PropLockEnabled && GetEntityMoveType(this.entindex) == MOVETYPE_NOCLIP;
	}

	public void GetBodyOrigin(float origin[3])
	{
		if (this.PropLockEnabled)
			origin = g_aPlayerStatsLockOrigin[this.entindex];
		else
			GetClientAbsOrigin(this.entindex, origin);
	}

	public void ReturnToBody()
	{
		TeleportEntity(this.entindex, g_aPlayerStatsLockOrigin[this.entindex], NULL_VECTOR, ZERO_VECTOR);
	}

	public bool ToggleFreecam(bool toggle)
	{
		if (this.IsInFreecam() == toggle)
			return false;

		int client = this.entindex;
		int solidFlags = GetEntProp(client, Prop_Send, "m_usSolidFlags");

		if (toggle)
		{
			if (!ph_prop_freecam_enabled.BoolValue || !this.PropLockEnabled)
				return false;

			if (GetEntityFlags(client) & FL_DUCKING)
				return false;

			SetEntityMoveType(client, MOVETYPE_NOCLIP);

			SetEntProp(client, Prop_Send, "m_usSolidFlags", solidFlags | view_as<int>(FSOLID_NOT_SOLID));

			SetVariantInt(false);
			AcceptEntityInput(client, "SetForcedTauntCam");

			SetFreecamNetworking(client, true);
		}
		else
		{
			this.ReturnToBody();
			SetEntityMoveType(client, MOVETYPE_NONE);
			SetEntProp(client, Prop_Send, "m_usSolidFlags", solidFlags & ~view_as<int>(FSOLID_NOT_SOLID));

			SetVariantInt(this.InForcedTauntCam);
			AcceptEntityInput(client, "SetForcedTauntCam");

			SetFreecamNetworking(client, false);
		}

		return true;
	}

	public bool TogglePropLock(bool toggle, bool playSound = true)
	{
		if (this.PropLockEnabled == toggle)
			return false;
		
		int client = this.entindex;
		
		if (toggle)
		{
			if (IsPlayerInHurtTrigger(client))
			{
				PrintHintText(client, "%t", "PH_PropLock_Hazard");
				return false;
			}

			GetClientAbsOrigin(client, g_aPlayerStatsLockOrigin[client]);

			CFakeProp prop = CFakeProp.CreateFromPlayer(this);
			if (!prop.IsValid())
			{
				PrintHintText(client, "%t", "PH_PropLock_Unavailable");
				return false;
			}

			if (prop.IsObstructed())
			{
				prop.Destroy();
				PrintHintText(client, "%t", "PH_PropLock_Obstructed");
				return false;
			}

			this.PropLockEnabled = true;
			g_FakeProp[client] = EntIndexToEntRef(prop.index);

			PSM_SDKHook(prop.index, SDKHook_OnTakeDamage, FakeProp_OnTakeDamage);
			PSM_SDKHook(prop.index, SDKHook_TraceAttack, FakeProp_TraceAttack);
			prop.SetupLockedProp();

			SetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", ZERO_VECTOR);
			SetEntityMoveType(client, MOVETYPE_NONE);

			SetEntitySolid(client, SOLID_NONE);
			SetEntityCollisionGroup(client, view_as<int>(COLLISION_GROUP_IN_VEHICLE));
			SetEntityRenderMode(client, RENDER_NONE);
			SetEntityFlags(client, GetEntityFlags(client) | FL_NOTARGET);
			TF2_AddCondition(client, TFCond_ImmuneToPushback);

			SetEntProp(client, Prop_Data, "m_takedamage", DAMAGE_NO);

			SetVariantInt(false);
			AcceptEntityInput(client, "SetCustomModelRotates");

			PrintHintText(client, "%t", "PH_PropLock_Enabled");
		}
		else
		{
			if (IsClientInGame(client))
			{
				if (!this.ToggleFreecam(false) && GetEntityMoveType(client) == MOVETYPE_NONE)
					this.ReturnToBody();

				SetFreecamNetworking(client, false);
			}

			this.PropLockEnabled = false;

			if (IsClientInGame(client))
			{
				SetEntProp(client, Prop_Send, "m_usSolidFlags", GetEntProp(client, Prop_Send, "m_usSolidFlags") & ~view_as<int>(FSOLID_NOT_SOLID));
				SetEntitySolid(client, SOLID_BBOX);
				SetEntityCollisionGroup(client, view_as<int>(COLLISION_GROUP_PLAYER));
				SetEntityRenderMode(client, RENDER_NORMAL);
				SetEntityFlags(client, GetEntityFlags(client) & ~FL_NOTARGET);
				TF2_RemoveCondition(client, TFCond_ImmuneToPushback);
				SetEntProp(client, Prop_Data, "m_takedamage", DAMAGE_YES);
				SetEntityMoveType(client, MOVETYPE_WALK);

				SetVariantInt(true);
				AcceptEntityInput(client, "SetCustomModelRotates");
			}

			this.DestroyLockedProp();
		}

		if (playSound)
			EmitSoundToClient(client, toggle ? LOCK_SOUND : UNLOCK_SOUND, _, SNDCHAN_STATIC);

		return true;
	}

	public void GetEffectiveModelName(char[] model, int size)
	{
		if (!GetEntPropString(this.entindex, Prop_Send, "m_iszCustomModel", model, size))
			GetEntPropString(this.entindex, Prop_Data, "m_ModelName", model, size);
	}

	public void Taunt()
	{
		if (!IsPlayerAlive(this.entindex) || TF2_GetClientTeam(this.entindex) != TFTeam_Props)
			return;
		
		if (GetGameTime() < this.NextTauntTime)
			return;
		
		int source = this.IsInFreecam() ? this.GetLockedProp().index : this.entindex;
		
		char sample[PLATFORM_MAX_PATH];
		int channel = SNDCHAN_STATIC, level = SNDLEVEL_NORMAL, pitch = SNDPITCH_NORMAL;
		float volume = SNDVOL_NORMAL;
		
		if (GetGameSoundParams(TAUNT_SOUND, channel, level, volume, pitch, sample, sizeof(sample), source))
		{
			// Shift the pitch a little so repeated taunts don't all sound the same
			pitch += GetRandomInt(-10, 10);
		}
		
		Action result = Forward_OnPlayerTaunt(this.entindex, sample, sizeof(sample), channel, level, volume, pitch);
		if (result >= Plugin_Handled || !sample[0])
			return;
		
		if (result == Plugin_Changed)
			PrecacheSound(sample);
		
		EmitSoundToAll(sample, source, channel, level, _, volume, pitch);
		
		this.NextTauntTime = GetGameTime() + ph_taunt_cooldown.FloatValue;
	}
	
	public CFakeProp GetLockedProp()
	{
		int ref = g_FakeProp[this.entindex];
		if (ref != 0)
		{
			int prop = EntRefToEntIndex(ref);
			if (prop != -1)
				return CFakeProp(prop);
		}

		return CFakeProp(-1);
	}

	public void DestroyLockedProp()
	{
		CFakeProp prop = this.GetLockedProp();
		g_FakeProp[this.entindex] = 0;

		if (prop.IsValid())
			prop.Destroy();
	}

	public int GetDecoyCount()
	{
		int count;
		for (int i = 0; i < g_Decoys.Length; i++)
		{
			int decoy = EntRefToEntIndex(g_Decoys.Get(i));
			if (decoy != -1 && GetEntPropEnt(decoy, Prop_Send, "m_hOwnerEntity") == this.entindex)
				count++;
		}

		return count;
	}

	public void DestroyDecoys()
	{
		for (int i = g_Decoys.Length - 1; i >= 0; i--)
		{
			int decoy = EntRefToEntIndex(g_Decoys.Get(i));
			if (decoy == -1 || GetEntPropEnt(decoy, Prop_Send, "m_hOwnerEntity") != this.entindex)
				continue;

			g_Decoys.Erase(i);
			CFakeProp(decoy).Destroy();
		}
	}

	public void PlaceDecoy()
	{
		int client = this.entindex;

		int max = ph_prop_decoy_max.IntValue;
		if (max <= 0 || GameRules_GetRoundState() != RoundState_Stalemate || this.PropLockEnabled)
		{
			PrintHintText(client, "%t", "PH_Decoy_Unavailable");
			return;
		}

		if (this.GetDecoyCount() >= max || this.NextDecoyTime > GetGameTime())
			return;

		CFakeProp decoy = CFakeProp.CreateFromPlayer(this);
		if (!decoy.IsValid())
		{
			PrintHintText(client, "%t", "PH_Decoy_Unavailable");
			return;
		}

		if (decoy.IsObstructed())
		{
			decoy.Destroy();
			PrintHintText(client, "%t", "PH_Decoy_Unavailable");
			return;
		}

		g_Decoys.Push(EntIndexToEntRef(decoy.index));
		this.NextDecoyTime = GetGameTime() + ph_prop_decoy_cooldown.FloatValue;

		PSM_SDKHook(decoy.index, SDKHook_OnTakeDamage, Decoy_OnTakeDamage);
		PSM_SDKHook(decoy.index, SDKHook_TraceAttack, FakeProp_TraceAttack);

		EmitSoundToAll(DECOY_PLACE_SOUND, decoy.index);
	}

	public void Reset()
	{
		this.PropType = Prop_None;
		this.PropIndex = -1;
		this.OldMaxHealth = 0;
		this.InForcedTauntCam = true;
		this.HasReceivedBonus = false;
		this.WasPropThisRound = false;
		this.NextTauntTime = -1.0;
		this.NextDecoyTime = -1.0;
		this.TogglePropLock(false, false);
		this.DestroyDecoys();
	}
};
