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

static StringMap g_Offsets;
static GameData g_GameConf;

void Offsets_Init(GameData gameconf)
{
	g_Offsets = new StringMap();
	g_GameConf = view_as<GameData>(CloneHandle(gameconf));
}

any GetOffset(const char[] key)
{
	int offset;
	if (!g_Offsets.GetValue(key, offset))
	{
		offset = ResolveRelativeOffset(g_GameConf, key);
		g_Offsets.SetValue(key, offset);
	}

	return offset;
}

any GetStructOffset(const char[] key)
{
	int offset = g_GameConf.GetOffset(key);
	if (offset == -1)
	{
		ThrowError("Offset '%s' is missing from gamedata", key);
	}

	return offset;
}

static int ResolveRelativeOffset(GameData gameconf, const char[] key)
{
	char spec[64];
	if (!gameconf.GetKeyValue(key, spec, sizeof(spec)))
	{
		ThrowError("Relative offset '%s' is missing from gamedata", key);
	}

	int sign = 1;
	int split = FindCharInString(spec, '+');
	if (split == -1)
	{
		split = FindCharInString(spec, '-');
		sign = -1;
	}
	if (split == -1)
	{
		ThrowError("Relative offset '%s' has a malformed spec '%s' (expected 'Class::prop+delta')", key, spec);
	}

	char anchor[64];
	strcopy(anchor, sizeof(anchor), spec);
	anchor[split] = '\0';
	int delta = sign * StringToInt(spec[split + 1]);

	int sep = StrContains(anchor, "::");
	if (sep == -1)
	{
		ThrowError("Anchor '%s' for offset '%s' must be qualified as 'Class::prop'", anchor, key);
	}

	char cls[64];
	strcopy(cls, sizeof(cls), anchor);
	cls[sep] = '\0';

	int base = FindSendPropInfo(cls, anchor[sep + 2]);
	if (base <= 0)
	{
		ThrowError("Anchor '%s' for offset '%s' could not be resolved (FindSendPropInfo returned %d)", anchor, key, base);
	}

	int offset = base + delta;
	LogMessage("Resolved offset %s = %d (anchor %s at %d, delta %d)", key, offset, anchor, base, delta);

	return offset;
}
