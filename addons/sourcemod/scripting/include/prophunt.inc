/*
 * Copyright (C) 2021  Mikusch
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

#if defined _prophunt_included
 #endinput
#endif
#define _prophunt_included

/**
 * Called when a player has successfully disguised as a prop.
 *
 * @param client		The client index.
 * @param model			The model name.
 */
forward void PropHunt_OnPlayerDisguised(int client, const char[] model);

/**
 * Called when a player taunts. Only props have a taunt sound by default.
 * To play a game sound, fill in the parameters with GetGameSoundParams.
 *
 * @param client		The client index.
 * @param sample		Sound file to play, empty if the player has no taunt sound.
 * @param maxlength		Maximum length of the sample buffer.
 * @param channel		Channel to emit on.
 * @param level			Sound level.
 * @param volume		Sound volume.
 * @param pitch			Sound pitch.
 *
 * @return Plugin_Changed to apply changes, Plugin_Handled or Plugin_Stop to block the taunt, Plugin_Continue otherwise.
 */
forward Action PropHunt_OnPlayerTaunt(int client, char[] sample, int maxlength, int &channel, int &level, float &volume, int &pitch);

public SharedPlugin __pl_prophunt =
{
	name = "prophunt",
	file = "prophunt.smx",
#if defined REQUIRE_PLUGIN
	required = 1,
#else
	required = 0,
#endif
};
