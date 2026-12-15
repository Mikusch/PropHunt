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
 * @note To play a game sound, fill in the parameters with GetGameSoundParams.
 *
 * @param client		The client index.
 * @param sample		Sound file to play.
 * @param maxlength		Maximum length of the sample buffer.
 * @param channel		Channel to emit on.
 * @param volume		Sound volume.
 * @param pitch			Sound pitch.
 * @param auto			True if the prop was forced to taunt automatically, false if they used the taunt key.
 *
 * @return Plugin_Changed to apply changes, Plugin_Handled or Plugin_Stop to block the taunt, Plugin_Continue otherwise.
 */
forward Action PropHunt_OnPlayerTaunt(int client, char[] sample, int maxlength, int &channel, float &volume, int &pitch, bool auto);

/**
 * Called when a Hunter destroys a prop's decoy.
 *
 * @param client		The client index of the prop who placed the decoy.
 * @param attacker		The client index of the Hunter.
 */
forward void PropHunt_OnDecoyDestroyed(int client, int attacker);

/**
 * Returns whether Hunters are seeking, which is during the round once setup has ended.
 *
 * @return		True if Hunters are seeking.
 */
native bool PropHunt_IsSeekingTime();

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

#if !defined REQUIRE_PLUGIN
public void __pl_prophunt_SetNTVOptional()
{
	MarkNativeAsOptional("PropHunt_IsSeekingTime");
}
#endif
