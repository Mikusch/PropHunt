#pragma semicolon 1
#pragma newdecls required

static PHPropType g_aPlayerStatsPropType[MAXPLAYERS + 1];
static int g_aPlayerStatsPropIndex[MAXPLAYERS + 1];
static int g_aPlayerStatsLockedProp[MAXPLAYERS + 1];
static bool g_aPlayerStatsPropLockEnabled[MAXPLAYERS + 1];
static bool g_aPlayerStatsInForcedTauntCam[MAXPLAYERS + 1];
static bool g_aPlayerStatsHasReceivedBonus[MAXPLAYERS + 1];
static bool g_aPlayerStatsCanSpawnInSetup[MAXPLAYERS + 1];
static float g_aPlayerStatsNextTauntTime[MAXPLAYERS + 1];
static float g_aPlayerStatsNextDecoyTime[MAXPLAYERS + 1];
static float g_aPlayerStatsLockOrigin[MAXPLAYERS + 1][3];
static bool g_aPlayerStatsBodyDucked[MAXPLAYERS + 1];
static float g_aPlayerStatsBodyViewOffset[MAXPLAYERS + 1][3];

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
	
	property CFakeProp LockedProp
	{
		public get()
		{
			int ref = g_aPlayerStatsLockedProp[this.entindex];
			return CFakeProp(ref != 0 ? EntRefToEntIndex(ref) : -1);
		}
		public set(CFakeProp prop)
		{
			g_aPlayerStatsLockedProp[this.entindex] = prop.IsValid() ? EntIndexToEntRef(prop.index) : 0;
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
		}
	}
	
	property bool CanSpawnInSetup
	{
		public get()
		{
			return g_aPlayerStatsCanSpawnInSetup[this.entindex];
		}
		public set(bool canSpawnInSetup)
		{
			g_aPlayerStatsCanSpawnInSetup[this.entindex] = canSpawnInSetup;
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

	public int GetMaxHealth()
	{
		return SDKCall_CBaseEntity_GetMaxHealth(this.entindex);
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

		if (toggle)
		{
			if (!ph_prop_freecam_enabled.BoolValue || !this.PropLockEnabled)
				return false;

			g_aPlayerStatsBodyDucked[client] = (GetEntityFlags(client) & FL_DUCKING) != 0;
			GetEntPropVector(client, Prop_Data, "m_vecViewOffset", g_aPlayerStatsBodyViewOffset[client]);

			SetEntityMoveType(client, MOVETYPE_NOCLIP);

			SetVariantInt(false);
			AcceptEntityInput(client, "SetForcedTauntCam");

			SetFreecamNetworking(client, true);
		}
		else
		{
			this.ReturnToBody();
			SetEntityMoveType(client, MOVETYPE_NONE);

			if (g_aPlayerStatsBodyDucked[client])
			{
				SetEntityFlags(client, GetEntityFlags(client) | FL_DUCKING);
				SetEntProp(client, Prop_Send, "m_bDucked", true);
				SetEntProp(client, Prop_Send, "m_bDucking", false);
				SetEntPropVector(client, Prop_Data, "m_vecViewOffset", g_aPlayerStatsBodyViewOffset[client]);
			}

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
			this.LockedProp = prop;
			prop.SetupLockedProp();

			SetEntPropVector(client, Prop_Data, "m_vecAbsVelocity", ZERO_VECTOR);
			SetEntityMoveType(client, MOVETYPE_NONE);

			SetEntitySolid(client, SOLID_NONE);
			SetEntityCollisionGroup(client, view_as<int>(COLLISION_GROUP_IN_VEHICLE));
			SetEntityRenderMode(client, RENDER_NONE);
			SetEntityFlags(client, GetEntityFlags(client) | FL_NOTARGET | FL_DONTTOUCH);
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
				SetEntitySolid(client, SOLID_BBOX);
				SetEntityCollisionGroup(client, view_as<int>(COLLISION_GROUP_PLAYER));
				SetEntityRenderMode(client, RENDER_NORMAL);
				SetEntityFlags(client, GetEntityFlags(client) & ~(FL_NOTARGET | FL_DONTTOUCH));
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
		
		int source = this.IsInFreecam() ? this.LockedProp.index : this.entindex;
		
		char sample[PLATFORM_MAX_PATH];
		int channel = SNDCHAN_STATIC, level, pitch = SNDPITCH_NORMAL;
		float volume = SNDVOL_NORMAL;
		
		if (GetGameSoundParams(TAUNT_SOUND, channel, level, volume, pitch, sample, sizeof(sample), source))
		{
			// Shift the pitch a little so repeated taunts don't all sound the same
			pitch += GetRandomInt(-10, 10);
		}
		
		Action result = Forward_OnPlayerTaunt(this.entindex, sample, sizeof(sample), channel, volume, pitch);
		if (result >= Plugin_Handled || !sample[0])
			return;
		
		if (result == Plugin_Changed)
			PrecacheSound(sample);
		
		EmitSoundToAll(sample, source, channel, SNDLEVEL_MINIBIKE, _, volume, pitch);
		
		this.NextTauntTime = GetGameTime() + ph_taunt_cooldown.FloatValue;
	}
	
	public void DestroyLockedProp()
	{
		CFakeProp prop = this.LockedProp;
		this.LockedProp = CFakeProp(-1);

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
		if (max <= 0 || this.PropLockEnabled)
			return;

		if (GameRules_GetRoundState() != RoundState_Stalemate)
		{
			PrintHintText(client, "%t", "PH_Decoy_NotInRound");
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
			PrintHintText(client, "%t", "PH_Decoy_Obstructed");
			return;
		}

		decoy.SetupDecoy();
		this.NextDecoyTime = GetGameTime() + ph_prop_decoy_cooldown.FloatValue;

		EmitSoundToAll(DECOY_PLACE_SOUND, decoy.index);
	}

	public void Reset()
	{
		this.PropType = Prop_None;
		this.PropIndex = -1;
		this.InForcedTauntCam = true;
		this.HasReceivedBonus = false;
		this.CanSpawnInSetup = true;
		this.NextTauntTime = -1.0;
		this.NextDecoyTime = -1.0;
		this.TogglePropLock(false, false);
		this.DestroyDecoys();
	}
};
