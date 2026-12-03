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
 * Called when a prop taunts.
 * To play a game sound, fill in the parameters with GetGameSoundParams.
 *
 * @param client		The client index.
 * @param sample		Sound file to play.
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
