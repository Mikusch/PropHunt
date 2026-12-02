/**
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

static GlobalForward g_ForwardOnPlayerDisguised;
static GlobalForward g_ForwardOnPlayerTaunt;

void Forwards_Init()
{
	g_ForwardOnPlayerDisguised = new GlobalForward("PropHunt_OnPlayerDisguised", ET_Ignore, Param_Cell, Param_String);
	g_ForwardOnPlayerTaunt = new GlobalForward("PropHunt_OnPlayerTaunt", ET_Hook, Param_Cell, Param_String, Param_Cell, Param_CellByRef, Param_CellByRef, Param_FloatByRef, Param_CellByRef);
}

void Forward_OnPlayerDisguised(int client, const char[] model)
{
	Call_StartForward(g_ForwardOnPlayerDisguised);
	Call_PushCell(client);
	Call_PushString(model);
	Call_Finish();
}

Action Forward_OnPlayerTaunt(int client, char[] sample, int maxlength, int &channel, int &level, float &volume, int &pitch)
{
	char newSample[PLATFORM_MAX_PATH];
	strcopy(newSample, sizeof(newSample), sample);
	int newChannel = channel, newLevel = level, newPitch = pitch;
	float newVolume = volume;
	
	Action result = Plugin_Continue;
	
	Call_StartForward(g_ForwardOnPlayerTaunt);
	Call_PushCell(client);
	Call_PushStringEx(newSample, sizeof(newSample), SM_PARAM_STRING_UTF8 | SM_PARAM_STRING_COPY, SM_PARAM_COPYBACK);
	Call_PushCell(sizeof(newSample));
	Call_PushCellRef(newChannel);
	Call_PushCellRef(newLevel);
	Call_PushFloatRef(newVolume);
	Call_PushCellRef(newPitch);
	Call_Finish(result);
	
	if (result == Plugin_Changed)
	{
		strcopy(sample, maxlength, newSample);
		channel = newChannel;
		level = newLevel;
		volume = newVolume;
		pitch = newPitch;
	}
	
	return result;
}
