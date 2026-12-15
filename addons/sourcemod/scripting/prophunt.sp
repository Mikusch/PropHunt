#include <sourcemod>
#include <sdktools>
#include <tf2_stocks>
#include <sdkhooks>
#include <regex>
#include <morecolors>
#include <dhooks>
#include <StaticProps>
#include <tf2attributes>
#include <tf2items>
#include <tf_econ_data>
#include <pluginstatemanager>
#include <safeproxy>

#pragma semicolon 1
#pragma newdecls required

#define PLUGIN_VERSION	"2.0.0"

// Globals
bool g_IsMapRunning;
bool g_InSetup;
bool g_IsLastPropStanding;
bool g_InHealthKitTouch;
int g_RoundTimer = INVALID_ENT_REFERENCE;
ArrayList g_Decoys;
ArrayList g_SetupSpawnBlockedAccounts;
Handle g_StaticPropInfoTimer;
Handle g_PropUpdateTimer;
Handle g_ChatTipTimer;
Handle g_ControlPointBonusTimer;

// ConVars
ConVar ph_prop_min_size;
ConVar ph_prop_max_size;
ConVar ph_prop_select_distance;
ConVar ph_prop_max_health;
ConVar ph_prop_afterburn_immune;
ConVar ph_prop_proplock_enabled;
ConVar ph_prop_freecam_enabled;
ConVar ph_prop_decoy_max;
ConVar ph_prop_decoy_cooldown;
ConVar ph_prop_decoy_stun_duration;
ConVar ph_taunt_cooldown;
ConVar ph_taunt_auto_interval;
ConVar ph_hunter_damage_modifier_gun;
ConVar ph_hunter_damage_modifier_melee;
ConVar ph_hunter_damage_modifier_flamethrower;
ConVar ph_hunter_damage_modifier_projectile;
ConVar ph_hunter_damage_modifier_scoutprimary_push;
ConVar ph_hunter_setup_freeze;
ConVar ph_hunter_grapplinghook_enabled;
ConVar ph_last_prop_speed_boost;
ConVar ph_last_prop_stun_duration;
ConVar ph_bonus_refresh_interval;
ConVar ph_chat_tip_interval;
ConVar ph_healing_modifier;
ConVar ph_flamethrower_velocity;
ConVar ph_open_doors_after_setup;
ConVar ph_setup_truce;
ConVar ph_setup_time;
ConVar ph_round_time;
ConVar ph_relay_name;
ConVar ph_gravity_modifier;

ConVar mp_bonusroundtime;
ConVar tf_arena_round_time;
ConVar tf_avoidteammates;

#include "prophunt/shareddefs.sp"
#include "prophunt/methodmaps.sp"
#include "prophunt/fakeprop.sp"
#include "prophunt/structs.sp"

#include "prophunt/console.sp"
#include "prophunt/convars.sp"
#include "prophunt/dhooks.sp"
#include "prophunt/events.sp"
#include "prophunt/forwards.sp"
#include "prophunt/natives.sp"
#include "prophunt/offsets.sp"
#include "prophunt/sdkcalls.sp"
#include "prophunt/sdkhooks.sp"
#include "prophunt/selfdamage.sp"
#include "prophunt/util.sp"

public Plugin myinfo =
{
	name = "PropHunt Neu",
	author = "Mikusch",
	description = "A modern PropHunt plugin for Team Fortress 2",
	version = PLUGIN_VERSION,
	url = "https://github.com/Mikusch/PropHunt"
}

public void OnPluginStart()
{
	GameData gameconf = new GameData("prophunt");
	if (!gameconf)
		SetFailState("Could not find prophunt gamedata");
	
	PSM_Init("ph_enabled", gameconf);
	PSM_AddPluginStateChangedHook(OnPluginStateChanged_Pre, true);
	PSM_AddPluginStateChangedHook(OnPluginStateChanged);
	
	Offsets_Init(gameconf);
	SDKCalls_Init(gameconf);
	
	delete gameconf;
	
	DHooks_Init();
	Console_Init();
	ConVars_Init();
	Events_Init();
	Forwards_Init();
	SDKHooks_Init();
	SelfDamage_Init();
	
	PSM_AddNormalSoundHook(NormalSoundHook);
	PSM_AddTempEntHook("TFBlood", TempEnt_TFBlood);
	
	LoadTranslations("common.phrases");
	LoadTranslations("prophunt.phrases");
	
	g_PropConfigs = new ArrayList(sizeof(PropConfig));
	g_Decoys = new ArrayList();
	g_SetupSpawnBlockedAccounts = new ArrayList();
	
	ReadPropConfig();
}

public void OnPluginEnd()
{
	if (PSM_IsEnabled())
		PSM_SetPluginState(false);
}

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	RegPluginLibrary("prophunt");

	Natives_Init();

	return APLRes_Success;
}

public void OnMapStart()
{
	g_IsMapRunning = true;
	
	ReadMapConfig();
}

public void OnMapEnd()
{
	g_IsMapRunning = false;
	g_CurrentMapConfig.Clear();
	
	if (PSM_IsEnabled())
		PSM_SetPluginState(false);
}

public void OnConfigsExecuted()
{
	PSM_TogglePluginState();
}

public void OnEntityCreated(int entity, const char[] classname)
{
	if (!PSM_IsEnabled())
		return;
	
	DHooks_OnEntityCreated(entity);
	SDKHooks_OnEntityCreated(entity, classname);
	
	if (StrEqual(classname, "tf_logic_arena"))
	{
		// Prevent arena from trying to enable the control point
		DispatchKeyValue(entity, "CapEnableDelay", "0");
	}
	else if (StrEqual(classname, "trigger_capture_area"))
	{
		RemoveEntity(entity);
	}
}

public void OnEntityDestroyed(int entity)
{
	if (!PSM_IsEnabled())
		return;

	PSM_SDKUnhook(entity);

	if (entity <= MaxClients)
		return;

	SelfDamage_SettleProjectile(entity);

	// Dropped healthkits remove themselves when picked up, so their TouchPost hook never runs
	g_InHealthKitTouch = false;

	if (IsLockedProp(entity))
	{
		// Unlock without removing it a second time
		PHPlayer owner = PHPlayer(GetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity"));
		owner.LockedProp = CFakeProp(-1);
		owner.TogglePropLock(false);
	}

	int index = g_Decoys.FindValue(EntIndexToEntRef(entity));
	if (index != -1)
		g_Decoys.Erase(index);
}

public Action TF2_CalcIsAttackCritical(int client, int weapon, char[] weaponname, bool &result)
{
	if (!PSM_IsEnabled())
		return Plugin_Continue;
	
	if (!ShouldPlayerDealSelfDamage(client))
		return Plugin_Continue;
	
	if (!StrEqual(weaponname, "tf_weapon_flamethrower"))
		return Plugin_Continue;
	
	SelfDamage_OnFlameThrowerFire(client, weapon);

	// Allow Pyros to fly using their Flame Thrower
	ApplyFlameThrowerVelocity(client);
	
	return Plugin_Continue;
}

public void OnClientPutInServer(int client)
{
	if (!PSM_IsEnabled())
		return;
	
	PHPlayer(client).Reset();
	
	// Fixes arena HUD messing up
	if (!IsFakeClient(client))
		tf_arena_round_time.ReplicateToClient(client, "1");
}

public void OnClientPostAdminCheck(int client)
{
	if (!PSM_IsEnabled())
		return;
	
	if (g_InSetup && g_SetupSpawnBlockedAccounts.FindValue(GetSteamAccountID(client)) != -1)
		PHPlayer(client).CanSpawnInSetup = false;
}

public void OnClientDisconnect(int client)
{
	if (!PSM_IsEnabled())
		return;
	
	if (g_InSetup && IsClientInGame(client) && (!PHPlayer(client).CanSpawnInSetup || TF2_GetClientTeam(client) == TFTeam_Spectator))
	{
		int account = GetSteamAccountID(client);
		if (account != 0)
			g_SetupSpawnBlockedAccounts.Push(account);
	}
	
	CheckLastPropStanding(client);
	PHPlayer(client).TogglePropLock(false, false);
	PHPlayer(client).DestroyDecoys();
	SelfDamage_OnClientDisconnect(client);
}

public Action OnClientCommandKeyValues(int client, KeyValues kv)
{
	if (!PSM_IsEnabled() || !IsClientInGame(client))
		return Plugin_Continue;
	
	char command[64];
	kv.GetSectionName(command, sizeof(command));
	
	if (StrEqual(command, "+inspect_server"))
		PHPlayer(client).Taunt();
	
	return Plugin_Continue;
}

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon, int &subtype, int &cmdnum, int &tickcount, int &seed, int mouse[2])
{
	if (!PSM_IsEnabled())
		return Plugin_Continue;
	
	if (!IsPlayerAlive(client))
		return Plugin_Continue;
	
	int pressed = buttons & ~GetEntProp(client, Prop_Data, "m_nButtons");
	
	TFTeam team = TF2_GetClientTeam(client);
	
	// Band-aid fix to disallow any kind of movement during setup
	if (g_InSetup && team == TFTeam_Hunters && ph_hunter_setup_freeze.BoolValue)
	{
		SetEntProp(client, Prop_Send, "m_bAllowMoveDuringTaunt", false);
		SetEntPropFloat(client, Prop_Send, "m_flItemChargeMeter", 0.0, LOADOUT_POSITION_SECONDARY);
	}
	
	// Prop-only functionality below this point
	if (team != TFTeam_Props)
		return Plugin_Continue;
	
	// IN_ATTACK allows the player to pick a prop
	if (pressed & IN_ATTACK)
	{
		if (!PHPlayer(client).PropLockEnabled && GameRules_GetRoundState() != RoundState_TeamWin)
		{
			if (CanPlayerChangeProp(client))
			{
				char message[256];
				if (!SearchForProps(client, message, sizeof(message)) && message[0])
					CPrintToChat(client, message);
			}
			else
			{
				CPrintToChat(client, "%s %t", PLUGIN_TAG, "PH_PropSelect_NotAllowed");
			}
		}
	}
	
	// IN_ATTACK2 toggles the prop lock
	if (pressed & IN_ATTACK2 && !PHPlayer(client).IsInFreecam())
	{
		if (PHPlayer(client).PropLockEnabled)
		{
			PHPlayer(client).TogglePropLock(false);
		}
		else if (ph_prop_proplock_enabled.BoolValue)
		{
			if (GameRules_GetRoundState() != RoundState_Stalemate)
				PrintHintText(client, "%t", "PH_PropLock_NotInRound");
			else
				PHPlayer(client).TogglePropLock(true); // Shows its own reason when it fails
		}
	}
	
	// IN_ATTACK3 places a decoy
	if (pressed & IN_ATTACK3)
		PHPlayer(client).PlaceDecoy();
	
	// IN_RELOAD switches between first-person and third-person view
	if (pressed & IN_RELOAD && !PHPlayer(client).IsInFreecam())
	{
		bool value = PHPlayer(client).InForcedTauntCam = !PHPlayer(client).InForcedTauntCam;
		
		SetVariantInt(value);
		AcceptEntityInput(client, "SetForcedTauntCam");
		
		SetVariantInt(value);
		AcceptEntityInput(client, "SetCustomModelVisibletoSelf");
	}
	
	if (PHPlayer(client).PropLockEnabled)
	{
		// IN_JUMP lets a locked player fly their camera around, or undoes the prop lock if they can't
		if (pressed & IN_JUMP)
		{
			if (!PHPlayer(client).ToggleFreecam(!PHPlayer(client).IsInFreecam()))
				PHPlayer(client).TogglePropLock(false);
		}
		// Pressing movement keys will undo a prop lock, unless they move the camera
		else if (pressed & (IN_FORWARD | IN_BACK | IN_MOVELEFT | IN_MOVERIGHT) && !PHPlayer(client).IsInFreecam())
		{
			PHPlayer(client).TogglePropLock(false);
		}
	}
	
	// Sprays would come from the camera
	if (impulse == 201 && PHPlayer(client).IsInFreecam())
	{
		impulse = 0;
		return Plugin_Changed;
	}
	
	return Plugin_Continue;
}

public void OnPlayerRunCmdPost(int client, int buttons, int impulse, const float vel[3], const float angles[3], int weapon, int subtype, int cmdnum, int tickcount, int seed, const int mouse[2])
{
	if (!PSM_IsEnabled())
		return;
	
	int mode = GetEntProp(client, Prop_Send, "m_iObserverMode");
	if (mode != OBS_MODE_IN_EYE && mode != OBS_MODE_CHASE)
		return;
	
	// Keep observers of a freecamming player at the body, where their client sees it
	int target = GetEntPropEnt(client, Prop_Send, "m_hObserverTarget");
	if (!IsEntityClient(target) || !PHPlayer(target).IsInFreecam())
		return;
	
	float origin[3];
	PHPlayer(target).GetBodyOrigin(origin);
	DispatchKeyValueVector(client, "origin", origin);
}

public Action TF2Items_OnGiveNamedItem(int client, char[] classname, int itemDefIndex, Handle &item)
{
	if (!PSM_IsEnabled())
		return Plugin_Continue;
	
	// Props stay naked
	if (TF2_GetClientTeam(client) == TFTeam_Props)
		return Plugin_Handled;
	
	return Plugin_Continue;
}

void Precache()
{
	AddFileToDownloadsTable("sound/" ... LAST_PROP_SOUND);
	
	PrecacheSound("#" ... LAST_PROP_SOUND);
	PrecacheSound(LOCK_SOUND);
	PrecacheSound(UNLOCK_SOUND);
	PrecacheScriptSound(TAUNT_SOUND);
	PrecacheSound(DECOY_PLACE_SOUND);
	PrecacheScriptSound(DECOY_BREAK_SOUND);
	PrecacheParticleSystem(DECOY_BREAK_PARTICLE);
	
	PrecacheParticleSystem(PROP_BLEED_PARTICLE);
	PrecacheParticleSystem(PROP_BREAK_PARTICLE);
	PrecacheScriptSound(PROP_BREAK_SOUND);
}

void OnPluginStateChanged(bool enabled)
{
	if (enabled)
	{
		int entity = -1;
		while ((entity = FindEntityByClassname(entity, "*")) != -1)
		{
			char classname[64];
			if (!GetEntityClassname(entity, classname, sizeof(classname)))
				continue;
			
			OnEntityCreated(entity, classname);
		}
		
		for (int client = 1; client <= MaxClients; client++)
		{
			if (!IsClientInGame(client))
				continue;
			
			OnClientPutInServer(client);
		}
		
		Precache();

		g_StaticPropInfoTimer = CreateTimer(0.1, Timer_CheckStaticPropInfo, _, TIMER_REPEAT);
		g_PropUpdateTimer = CreateTimer(0.1, Timer_UpdateProps, _, TIMER_REPEAT);
		RestartChatTipTimer();
	}
	else
	{
		for (int client = 1; client <= MaxClients; client++)
		{
			if (!IsClientInGame(client))
				continue;

			PHPlayer(client).TogglePropLock(false, false);
			ClearPropReveal(client);

			if (TF2_GetClientTeam(client) == TFTeam_Props)
				HidePropControls(client);

			ClearCustomModel(client);
			SetEntityGravity(client, 1.0);
		}

		DestroyAllDecoys();

		delete g_StaticPropInfoTimer;
		delete g_PropUpdateTimer;
		delete g_ChatTipTimer;
		delete g_ControlPointBonusTimer;

		g_InSetup = false;

		SDKHooks_RemoveControlPointGlows();

		if (g_IsMapRunning)
		{
			GameRules_SetProp("m_bTruceActive", false);

			if (GameRules_GetRoundState() >= RoundState_Preround)
				SetWinningTeam(TFTeam_Unassigned);
		}
	}
}

static void OnPluginStateChanged_Pre(bool enabled)
{
	if (enabled && g_IsMapRunning && GameRules_GetRoundState() >= RoundState_Preround)
		SetWinningTeam(TFTeam_Unassigned);
}

void RestartChatTipTimer()
{
	delete g_ChatTipTimer;
	
	if (ph_chat_tip_interval.FloatValue > 0.0)
		g_ChatTipTimer = CreateTimer(ph_chat_tip_interval.FloatValue, Timer_PrintChatTip, _, TIMER_REPEAT);
}

void ReadPropConfig()
{
	for (int i = 0; i < g_PropConfigs.Length; i++)
	{
		Regex regex = g_PropConfigs.Get(i, PropConfig::regex);
		delete regex;
	}
	
	g_PropConfigs.Clear();
	
	char file[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, file, sizeof(file), PROP_CONFIG_FILEPATH);
	
	KeyValues kv = new KeyValues("Props");
	if (kv.ImportFromFile(file))
	{
		if (kv.GotoFirstSubKey(false))
		{
			do
			{
				PropConfig config;
				config.ReadFromKv(kv);
				g_PropConfigs.PushArray(config);
			}
			while (kv.GotoNextKey(false));
			kv.GoBack();
		}
		kv.GoBack();
	}
	delete kv;
}

void ReadMapConfig()
{
	g_CurrentMapConfig.Clear();
	
	char file[PLATFORM_MAX_PATH];
	if (GetMapConfigFilepath(file, sizeof(file)))
	{
		KeyValues kv = new KeyValues("PropHunt");
		if (kv.ImportFromFile(file))
		{
			g_CurrentMapConfig.ReadFromKv(kv);
		}
		delete kv;
	}
}

bool SearchForProps(int client, char[] message, int maxlength)
{
	float eyePosition[3], eyeAngles[3], endPosition[3];
	GetClientEyePosition(client, eyePosition);
	GetClientEyeAngles(client, eyeAngles);
	GetAngleVectors(eyeAngles, endPosition, NULL_VECTOR, NULL_VECTOR);
	ScaleVector(endPosition, ph_prop_select_distance.FloatValue);
	AddVectors(eyePosition, endPosition, endPosition);
	
	ArrayList candidates = new ArrayList(sizeof(PropCandidate));
	
	// Static props skip trace filters, so only the world and solid static props block the view
	TR_TraceRayFilter(eyePosition, endPosition, MASK_SOLID, RayType_EndPoint, TraceEntityFilter_IgnoreEntities);
	TR_GetEndPosition(endPosition);
	
	// A static prop hit reports the world, with the prop index + 1 as the hitbox
	if (TR_GetEntityIndex() == 0 && TR_GetHitBoxIndex() > 0)
		AddPropCandidate(candidates, Prop_Static, TR_GetHitBoxIndex() - 1, true, 1.0, false);
	
	TR_EnumerateEntities(eyePosition, endPosition, PARTITION_SOLID_EDICTS, RayType_EndPoint, TraceEntityEnumerator_AddPropCandidates, candidates);
	
	// Traces ignore non-solid static props, so test their bounds instead
	float mins[3], maxs[3];
	for (int i = 0; i < 3; i++)
	{
		mins[i] = eyePosition[i] < endPosition[i] ? eyePosition[i] : endPosition[i];
		maxs[i] = eyePosition[i] > endPosition[i] ? eyePosition[i] : endPosition[i];
	}
	
	int props[256];
	int count = StaticProp_FindInBox(props, sizeof(props), mins, maxs);
	for (int i = 0; i < count; i++)
	{
		SolidType_t solid;
		float fraction;
		if (StaticProp_GetSolidType(props[i], solid) && solid == SOLID_NONE && IntersectRayWithStaticProp(props[i], eyePosition, endPosition, fraction))
			AddPropCandidate(candidates, Prop_Static, props[i], false, fraction, fraction == 0.0);
	}
	
	candidates.SortCustom(SortFuncADTArray_PropCandidates);
	
	bool found;
	float maxFraction = 1.0;
	for (int i = 0; i < candidates.Length && !found; i++)
	{
		PropCandidate candidate;
		candidates.GetArray(i, candidate);
		
		if (!candidate.containsEye)
		{
			// The nearest solid prop is under the crosshair and hides everything behind it
			if (candidate.fraction > maxFraction)
				continue;
			
			if (candidate.solid)
				maxFraction = candidate.fraction;
		}
		
		char error[256];
		if (candidate.type == Prop_Static)
			found = SelectStaticProp(client, candidate.index, error, sizeof(error));
		else
			found = SelectEntityProp(client, candidate.index, error, sizeof(error));
		
		// Props around the player would hide why the prop they are looking at can't be used
		if (!found && !message[0] && !candidate.containsEye)
			strcopy(message, maxlength, error);
	}
	
	delete candidates;
	return found;
}

void AddPropCandidate(ArrayList candidates, PHPropType type, int index, bool solid, float fraction, bool containsEye)
{
	PropCandidate candidate;
	candidate.type = type;
	candidate.index = index;
	candidate.solid = solid;
	candidate.fraction = fraction;
	candidate.containsEye = containsEye;
	candidates.PushArray(candidate);
}

bool SelectEntityProp(int client, int entity, char[] message, int maxlength)
{
	if (!HasEntProp(entity, Prop_Data, "m_ModelName"))
		return false;
	
	char model[PLATFORM_MAX_PATH];
	GetEntPropString(entity, Prop_Data, "m_ModelName", model, sizeof(model));
	
	if (!DoModelNameChecks(client, model, message, maxlength))
		return false;
	
	float mins[3], maxs[3];
	GetEntPropVector(entity, Prop_Data, "m_vecMins", mins);
	GetEntPropVector(entity, Prop_Data, "m_vecMaxs", maxs);
	
	if (!DoModelSizeChecks(client, model, mins, maxs, message, maxlength))
		return false;
	
	SetCustomModel(client, model, Prop_Entity, EntIndexToEntRef(entity));
	
	SetEntProp(client, Prop_Send, "m_bForcedSkin", true);
	SetEntProp(client, Prop_Send, "m_nForcedSkin", GetEntitySkin(entity));
	
	return true;
}

bool SelectStaticProp(int client, int index, char[] message, int maxlength)
{
	char name[PLATFORM_MAX_PATH];
	if (!StaticProp_GetModelName(index, name, sizeof(name)))
		return false;
	
	if (!DoModelNameChecks(client, name, message, maxlength))
		return false;
	
	float obbMins[3], obbMaxs[3];
	if (!StaticProp_GetOBBBounds(index, obbMins, obbMaxs))
		return false;
	
	if (!DoModelSizeChecks(client, name, obbMins, obbMaxs, message, maxlength))
		return false;
	
	SetCustomModel(client, name, Prop_Static, index);
	
	return true;
}

bool DoModelNameChecks(int client, const char[] model, char[] message, int maxlength)
{
	// Ignore brush entities
	if (model[0] == '*')
		return false;
	
	// Ignore the model if the player is already disguised as it
	char customModel[PLATFORM_MAX_PATH];
	if (GetEntPropString(client, Prop_Send, "m_iszCustomModel", customModel, sizeof(customModel)) > 0 && StrEqual(customModel, model))
		return false;
	
	// Ignore the model if this is the player's actual playermodel
	if (GetEntProp(client, Prop_Data, "m_nModelIndex") == PrecacheModel(model))
		return false;
	
	// Is this prop blacklisted?
	if (IsPropBlacklisted(model) || (!g_CurrentMapConfig.IsWhitelisted(model) && g_CurrentMapConfig.IsBlacklisted(model)))
	{
		char modelTidyName[PLATFORM_MAX_PATH];
		GetModelTidyName(model, modelTidyName, sizeof(modelTidyName));
		
		Format(message, maxlength, "%s %T", PLUGIN_TAG, "PH_PropSelect_CannotDisguise", client, modelTidyName, "PH_PropSelect_Blacklisted", client);
		return false;
	}
	
	return true;
}

bool DoModelSizeChecks(int client, const char[] model, const float mins[3], const float maxs[3], char[] message, int maxlength)
{
	float size = GetVectorDistance(mins, maxs);
	
	char modelTidyName[PLATFORM_MAX_PATH];
	GetModelTidyName(model, modelTidyName, sizeof(modelTidyName));
	
	if (size < ph_prop_min_size.FloatValue)
	{
		Format(message, maxlength, "%s %T", PLUGIN_TAG, "PH_PropSelect_CannotDisguise", client, modelTidyName, "PH_PropSelect_TooSmall", client);
		return false;
	}
	
	if (size > ph_prop_max_size.FloatValue)
	{
		Format(message, maxlength, "%s %T", PLUGIN_TAG, "PH_PropSelect_CannotDisguise", client, modelTidyName, "PH_PropSelect_TooBig", client);
		return false;
	}
	
	return true;
}

void SetCustomModel(int client, const char[] model, PHPropType type, int index)
{
	int oldMaxHealth = PHPlayer(client).GetMaxHealth();
	
	ClearCustomModel(client);
	
	SetVariantString(model);
	AcceptEntityInput(client, "SetCustomModel");
	
	PropConfig config;
	bool hasConfig = GetConfigByModel(model, config);
	if (hasConfig)
	{
		SetVariantVector3D(config.offset);
		AcceptEntityInput(client, "SetCustomModelOffset");
		
		if (GetVectorLength(config.rotation, true) == 0.0)
		{
			AcceptEntityInput(client, "ClearCustomModelRotation");
		}
		else
		{
			SetVariantVector3D(config.rotation);
			AcceptEntityInput(client, "SetCustomModelRotation");
		}
	}
	else
	{
		SetVariantVector3D(ZERO_VECTOR);
		AcceptEntityInput(client, "SetCustomModelOffset");
		
		AcceptEntityInput(client, "ClearCustomModelRotation");
	}
	
	SetEntProp(client, Prop_Data, "m_bloodColor", DONT_BLEED);
	
	if (type != Prop_None)
	{
		int maxHealth = hasConfig && config.health > 0 ? config.health : GetPropHealth(type, index);
		if (maxHealth > 0)
			SetPropMaxHealth(client, maxHealth, oldMaxHealth);
	}
	
	Forward_OnPlayerDisguised(client, model);
	
	char modelTidyName[PLATFORM_MAX_PATH];
	GetModelTidyName(model, modelTidyName, sizeof(modelTidyName));
	
	CPrintToChat(client, "%s %t", PLUGIN_TAG, "PH_Disguise_Changed", modelTidyName);
}

void ClearCustomModel(int client, bool notify = false)
{
	TF2Attrib_RemoveCustomPlayerAttribute(client, "max health additive bonus");
	
	SetVariantString("");
	AcceptEntityInput(client, "SetCustomModel");
	
	SetVariantVector3D(ZERO_VECTOR);
	AcceptEntityInput(client, "SetCustomModelOffset");
	
	AcceptEntityInput(client, "ClearCustomModelRotation");
	
	SetVariantInt(1);
	AcceptEntityInput(client, "SetCustomModelRotates");
	
	SetVariantInt(1);
	AcceptEntityInput(client, "SetCustomModelVisibletoSelf");
	
	SetEntProp(client, Prop_Send, "m_bForcedSkin", false);
	SetEntProp(client, Prop_Send, "m_nForcedSkin", 0);
	
	SetEntProp(client, Prop_Data, "m_bloodColor", BLOOD_COLOR_RED);
	
	SetVariantString("ParticleEffectStop");
	AcceptEntityInput(client, "DispatchEffect");
	
	if (notify)
		CPrintToChat(client, "%s %t", PLUGIN_TAG, "PH_Disguise_Reset");
}

static int GetPropHealth(PHPropType type, int index)
{
	float mins[3], maxs[3];
	
	if (type == Prop_Static)
	{
		if (!StaticProp_GetOBBBounds(index, mins, maxs))
			return 0;
	}
	else if (type == Prop_Entity)
	{
		int entity = EntRefToEntIndex(index);
		if (entity == -1)
			return 0;
		
		if (IsEntityClient(entity))
		{
			if (TF2_GetClientTeam(entity) == TFTeam_Hunters)
				return PHPlayer(entity).GetMaxHealth();
		}
		else if (HasEntProp(entity, Prop_Data, "m_iMaxHealth") && GetEntProp(entity, Prop_Data, "m_iMaxHealth") > 1)
		{
			return GetEntProp(entity, Prop_Data, "m_iMaxHealth");
		}
		
		GetEntPropVector(entity, Prop_Data, "m_vecMins", mins);
		GetEntPropVector(entity, Prop_Data, "m_vecMaxs", maxs);
	}
	
	return RoundToCeil(GetVectorDistance(mins, maxs));
}

static void SetPropMaxHealth(int client, int maxHealth, int oldMaxHealth)
{
	// Keep big props killable
	if (ph_prop_max_health.IntValue > 0)
		maxHealth = Min(maxHealth, ph_prop_max_health.IntValue);
	
	// ClearCustomModel removed the old bonus, so this is the max health without it
	int baseMaxHealth = PHPlayer(client).GetMaxHealth();
	TF2Attrib_AddCustomPlayerAttribute(client, "max health additive bonus", float(maxHealth - baseMaxHealth));
	
	// Keep the health ratio when switching props
	float ratio = oldMaxHealth > 0 ? float(GetEntityHealth(client)) / float(oldMaxHealth) : 1.0;
	SetEntityHealth(client, Max(RoundToNearest(maxHealth * ratio), 1));
}

void ApplyFlameThrowerVelocity(int client)
{
	float velocityToAdd = ph_flamethrower_velocity.FloatValue;
	if (velocityToAdd <= 0.0)
		return;
	
	float velocity[3];
	GetEntPropVector(client, Prop_Data, "m_vecVelocity", velocity);
	
	// Scary values taken from Prop Hunt Redux
	if (velocity[0] < (velocityToAdd / 2.0) && velocity[0] > -(velocityToAdd / 2.0))
		velocity[0] *= 1.08;
	if (velocity[1] < (velocityToAdd / 2.0) && velocity[1] > -(velocityToAdd / 2.0))
		velocity[1] *= 1.08;
	if (velocity[2] > 0 && velocity[2] < velocityToAdd)
		velocity[2] = velocity[2] * 1.15;
	
	TeleportEntity(client, NULL_VECTOR, NULL_VECTOR, velocity);
}

void CheckLastPropStanding(int client)
{
	// Setup deaths are checked once setup ends
	if (g_IsLastPropStanding || !IsSeekingTime())
		return;
	
	if (!IsClientInGame(client) || !IsPlayerAlive(client) || TF2_GetClientTeam(client) != TFTeam_Props)
		return;
	
	// The prop that died or left is still counted
	if (GetAlivePropCount() == 2)
		StartLastPropStanding(client);
}

void StartLastPropStanding(int leavingProp = 0)
{
	g_IsLastPropStanding = true;
	
	EmitSoundToAll("#" ... LAST_PROP_SOUND, _, SNDCHAN_STATIC, SNDLEVEL_NONE);
	
	float stunDuration = ph_last_prop_stun_duration.FloatValue;
	
	if (stunDuration > 0.0)
		AddRoundTime(stunDuration);
	
	for (int client = 1; client <= MaxClients; client++)
	{
		if (client == leavingProp || !IsClientInGame(client) || !IsPlayerAlive(client))
			continue;
		
		TFTeam team = TF2_GetClientTeam(client);
		if (team == TFTeam_Hunters)
		{
			if (stunDuration > 0.0)
				TF2_StunPlayer(client, stunDuration, 0.0, TF_STUNFLAGS_LOSERSTATE);
		}
		else if (team == TFTeam_Props)
		{
			int maxHealth = PHPlayer(client).GetMaxHealth();
			if (GetEntityHealth(client) < maxHealth)
				SetEntityHealth(client, maxHealth);
			
			if (ph_last_prop_speed_boost.BoolValue)
				TF2_AddCondition(client, TFCond_SpeedBuffAlly);
			
			PrintHintText(client, "%t", "PH_LastProp_Bonus");
		}
	}
}

int GetAlivePropCount()
{
	int count = 0;
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && IsPlayerAlive(client) && TF2_GetClientTeam(client) == TFTeam_Props)
			count++;
	}
	
	return count;
}

void HidePropControls(int client)
{
	if (!IsFakeClient(client))
		PrintKeyHintText(client, "");
}

static void ShowPropControls(int client)
{
	PHPlayer player = PHPlayer(client);
	RoundState state = GameRules_GetRoundState();
	
	char controls[256];
	SetGlobalTransTarget(client);
	
	if (player.IsInFreecam())
	{
		AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_LeaveFreecam");
	}
	else if (player.PropLockEnabled)
	{
		AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_UnlockProp");
		
		if (ph_prop_freecam_enabled.BoolValue)
			AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_Freecam");
	}
	else
	{
		if (state != RoundState_TeamWin)
			AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_SelectProp");
		
		if (state == RoundState_Stalemate)
		{
			if (ph_prop_proplock_enabled.BoolValue)
				AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_LockProp");
			
			int maxDecoys = ph_prop_decoy_max.IntValue;
			if (maxDecoys > 0)
			{
				int left = maxDecoys - player.GetDecoyCount();
				float cooldown = player.NextDecoyTime - GetGameTime();
				
				if (left > 0 && cooldown > 0.0)
					AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_DecoyCooldown", left, maxDecoys, CeilToTenth(cooldown));
				else
					AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_Decoy", left, maxDecoys);
			}
		}
	}
	
	float tauntCooldown = player.NextTauntTime - GetGameTime();
	float autoTauntTime = IsAutoTauntActive() ? player.NextAutoTauntTime - GetGameTime() : 0.0;
	
	if (autoTauntTime > 0.0)
	{
		if (tauntCooldown > 0.0)
			AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_TauntCooldownAuto", CeilToTenth(tauntCooldown), CeilToTenth(autoTauntTime));
		else
			AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_TauntAuto", CeilToTenth(autoTauntTime));
	}
	else if (tauntCooldown > 0.0)
	{
		AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_TauntCooldown", CeilToTenth(tauntCooldown));
	}
	else
	{
		AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_Taunt");
	}
	
	if (!player.IsInFreecam())
		AppendControl(controls, sizeof(controls), "%t", "PH_PropControls_ThirdPerson");
	
	PrintKeyHintText(client, "%s", controls);
}

static float CeilToTenth(float value)
{
	return float(RoundToCeil(value * 10.0)) / 10.0;
}

static void AppendControl(char[] controls, int maxlength, const char[] format, any ...)
{
	char control[128];
	VFormat(control, sizeof(control), format, 4);
	
	if (controls[0])
		StrCat(controls, maxlength, " ");
	
	StrCat(controls, maxlength, control);
}

static void ConVarQuery_StaticPropInfo(QueryCookie cookie, int client, ConVarQueryResult result, const char[] cvarName, const char[] cvarValue, any expectedValue)
{
	// Client might have disconnected at this point
	if (!IsClientInGame(client))
		return;
	
	if (result == ConVarQuery_Okay)
	{
		int value;
		if (StringToIntEx(cvarValue, value) > 0 && value == expectedValue)
			return;
		
		KickClient(client, "%t", "PH_ConVarQuery_DisallowedValue", cvarName, cvarValue);
		return;
	}
	
	KickClient(client, "%t", "PH_ConVarQuery_QueryNotOkay", cvarName);
}

static Action NormalSoundHook(int clients[MAXPLAYERS], int &numClients, char sample[PLATFORM_MAX_PATH], int &entity, int &channel, float &volume, int &level, int &pitch, int &flags, char soundEntry[PLATFORM_MAX_PATH], int &seed)
{
	// Pain sounds would tell locked props apart from decoys
	if (IsEntityClient(entity) && PHPlayer(entity).PropLockEnabled && (StrContains(sample, "_pain", false) != -1 || StrContains(sample, "_autoonfire", false) != -1))
		return Plugin_Stop;
	
	return Plugin_Continue;
}

static Action TempEnt_TFBlood(const char[] te_name, const int[] players, int numClients, float delay)
{
	int entity = TE_ReadNum("entindex");
	if (IsEntityClient(entity) && IsClientInGame(entity) && GetEntProp(entity, Prop_Data, "m_bloodColor") == DONT_BLEED)
		return Plugin_Stop;
	
	return Plugin_Continue;
}

static bool g_FoundHurtTrigger;

bool IsPlayerInHurtTrigger(int client)
{
	float origin[3], mins[3], maxs[3];
	PHPlayer(client).GetBodyOrigin(origin);
	GetClientMins(client, mins);
	GetClientMaxs(client, maxs);

	g_FoundHurtTrigger = false;

	TR_EnumerateEntitiesHull(origin, origin, mins, maxs, PARTITION_TRIGGER_EDICTS, TraceEntityEnumerator_FindTouchingHurtTrigger, client);

	if (!g_FoundHurtTrigger)
		TR_EnumerateEntities(origin, DOWN_VECTOR, PARTITION_TRIGGER_EDICTS, RayType_Infinite, TraceEntityEnumerator_FindHurtTriggerBelow, client);

	bool inHurtTrigger = g_FoundHurtTrigger;
	g_FoundHurtTrigger = false;

	return inHurtTrigger;
}

static bool IsDamagingHurtTrigger(int entity)
{
	if (!FClassnameIs(entity, "trigger_hurt") || GetEntProp(entity, Prop_Data, "m_bDisabled"))
		return false;

	if (GetEntPropFloat(entity, Prop_Data, "m_flDamage") <= 0.0)
		return false;

	return (GetEntProp(entity, Prop_Data, "m_spawnflags") & (SF_TRIGGER_ALLOW_CLIENTS | SF_TRIGGER_ALLOW_ALL)) != 0;
}

static bool TraceEntityEnumerator_FindTouchingHurtTrigger(int entity, int client)
{
	if (!IsDamagingHurtTrigger(entity))
		return true;

	// The enumeration only tests bounding boxes, check against the actual brush
	Handle trace = TR_ClipCurrentRayToEntityEx(MASK_ALL, entity);
	bool didHit = TR_DidHit(trace);
	delete trace;

	g_FoundHurtTrigger = didHit;
	return !didHit;
}

static bool TraceEntityEnumerator_FindHurtTriggerBelow(int entity, int client)
{
	if (IsDamagingHurtTrigger(entity))
	{
		Handle trace = TR_ClipCurrentRayToEntityEx(MASK_PLAYERSOLID, entity);
		bool didHit = TR_DidHit(trace);

		float endPos[3];
		TR_GetEndPosition(endPos, trace);

		delete trace;

		if (didHit)
		{
			float origin[3];
			PHPlayer(client).GetBodyOrigin(origin);
			
			float mins[3], maxs[3];
			GetEntPropVector(client, Prop_Data, "m_vecMins", mins);
			GetEntPropVector(client, Prop_Data, "m_vecMaxs", maxs);
			
			// If it hit, do a second trace to determine whether the player is directly above the trigger
			trace = TR_TraceHullFilterEx(origin, endPos, mins, maxs, MASK_PLAYERSOLID, TraceEntityFilter_IgnorePlayerAndFakeProps, client);
			if (TR_DidHit(trace))
				didHit = false;
			delete trace;
		}
			
		g_FoundHurtTrigger = didHit;
		return !didHit;
	}
	
	return true;
}

static bool TraceEntityEnumerator_AddPropCandidates(int entity, ArrayList candidates)
{
	// Static props are passed as their prop index, the clip only hits an entity with that index if it is on the ray
	if (entity > 0 && IsValidEntity(entity) && !(GetEntProp(entity, Prop_Data, "m_fEffects") & EF_NODRAW))
	{
		Handle trace = TR_ClipCurrentRayToEntityEx(MASK_SOLID, entity);
		if (TR_DidHit(trace))
			AddPropCandidate(candidates, Prop_Entity, entity, true, TR_GetFraction(trace), TR_StartSolid(trace));
		delete trace;
	}
	
	return true;
}

static bool TraceEntityFilter_IgnoreEntities(int entity, int mask)
{
	return false;
}

static bool TraceEntityFilter_IgnorePlayerAndFakeProps(int entity, int mask, int client)
{
	return entity != client && !IsLockedProp(entity) && !IsDecoy(entity);
}

static int SortFuncADTArray_PropCandidates(int index1, int index2, Handle array, Handle hndl)
{
	PropCandidate candidate1, candidate2;
	view_as<ArrayList>(array).GetArray(index1, candidate1);
	view_as<ArrayList>(array).GetArray(index2, candidate2);
	
	if (candidate1.containsEye != candidate2.containsEye)
		return candidate1.containsEye ? 1 : -1;
	
	// Non-solid props are only tested by their bounds, so prefer what the crosshair actually hits
	if (candidate1.solid != candidate2.solid)
		return candidate1.solid ? -1 : 1;
	
	return FloatCompare(candidate1.fraction, candidate2.fraction);
}

static void Timer_CheckStaticPropInfo(Handle timer)
{
	// Query every Hunter for r_staticpropinfo to prevent cheating
	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && !IsFakeClient(client) && TF2_GetClientTeam(client) == TFTeam_Hunters)
			QueryClientConVar(client, "r_staticpropinfo", ConVarQuery_StaticPropInfo, 0);
	}
}

static void Timer_UpdateProps(Handle timer)
{
	for (int client = 1; client <= MaxClients; client++)
	{
		if (!IsClientInGame(client) || !IsPlayerAlive(client) || TF2_GetClientTeam(client) != TFTeam_Props)
			continue;
		
		// Locked props are immune to damage, so don't let them stay in hurt triggers that turned on or moved
		if (PHPlayer(client).PropLockEnabled && IsPlayerInHurtTrigger(client))
			PHPlayer(client).TogglePropLock(false);
		
		if (IsAutoTauntActive() && GetGameTime() >= PHPlayer(client).NextAutoTauntTime)
		{
			PHPlayer(client).ResetAutoTauntTime();
			PHPlayer(client).Taunt(true);
		}
		
		if (!IsFakeClient(client))
			ShowPropControls(client);
	}
}

void Timer_PrintChatTip(Handle timer)
{
	static int count;
	
	char phrase[32];
	Format(phrase, sizeof(phrase), "PH_Tip_%02d", ++count);
	
	if (TranslationPhraseExists(phrase))
	{
		// The first tip is a general info text including version number
		if (count == 1)
			CPrintToChatAll("%s %t", PLUGIN_TAG, phrase, PLUGIN_VERSION);
		else
			CPrintToChatAll("%s %t%t", PLUGIN_TAG, "PH_Tip_Prefix", phrase);
	}
	else
	{
		// All tips printed, loop around to the first one
		count = 0;
		Timer_PrintChatTip(timer);
	}
}
