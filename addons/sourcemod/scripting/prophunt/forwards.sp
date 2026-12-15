#pragma semicolon 1
#pragma newdecls required

static GlobalForward g_ForwardOnPlayerDisguised;
static GlobalForward g_ForwardOnPlayerTaunt;
static GlobalForward g_ForwardOnDecoyDestroyed;

void Forwards_Init()
{
	g_ForwardOnPlayerDisguised = new GlobalForward("PropHunt_OnPlayerDisguised", ET_Ignore, Param_Cell, Param_String);
	g_ForwardOnPlayerTaunt = new GlobalForward("PropHunt_OnPlayerTaunt", ET_Hook, Param_Cell, Param_String, Param_Cell, Param_CellByRef, Param_FloatByRef, Param_CellByRef, Param_Cell);
	g_ForwardOnDecoyDestroyed = new GlobalForward("PropHunt_OnDecoyDestroyed", ET_Ignore, Param_Cell, Param_Cell);
}

void Forward_OnPlayerDisguised(int client, const char[] model)
{
	Call_StartForward(g_ForwardOnPlayerDisguised);
	Call_PushCell(client);
	Call_PushString(model);
	Call_Finish();
}

Action Forward_OnPlayerTaunt(int client, char[] sample, int maxlength, int &channel, float &volume, int &pitch, bool auto)
{
	char newSample[PLATFORM_MAX_PATH];
	strcopy(newSample, sizeof(newSample), sample);
	int newChannel = channel, newPitch = pitch;
	float newVolume = volume;
	
	Action result = Plugin_Continue;
	
	Call_StartForward(g_ForwardOnPlayerTaunt);
	Call_PushCell(client);
	Call_PushStringEx(newSample, sizeof(newSample), SM_PARAM_STRING_UTF8 | SM_PARAM_STRING_COPY, SM_PARAM_COPYBACK);
	Call_PushCell(sizeof(newSample));
	Call_PushCellRef(newChannel);
	Call_PushFloatRef(newVolume);
	Call_PushCellRef(newPitch);
	Call_PushCell(auto);
	Call_Finish(result);
	
	if (result == Plugin_Changed)
	{
		strcopy(sample, maxlength, newSample);
		channel = newChannel;
		volume = newVolume;
		pitch = newPitch;
	}

	return result;
}

void Forward_OnDecoyDestroyed(int client, int attacker)
{
	Call_StartForward(g_ForwardOnDecoyDestroyed);
	Call_PushCell(client);
	Call_PushCell(attacker);
	Call_Finish();
}
