#pragma semicolon 1
#pragma newdecls required

void Natives_Init()
{
	CreateNative("PropHunt_IsSeekingTime", Native_IsSeekingTime);
}

static int Native_IsSeekingTime(Handle plugin, int numParams)
{
	return IsSeekingTime();
}
