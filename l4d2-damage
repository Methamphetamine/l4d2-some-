#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <sdkhooks>

#include <left4dhooks>

#define TYPE_FIRES			(1<<0)
#define TYPE_EXPLO			(1<<1)

#define SND_EXPL1 "weapons/flaregun/gunfire/flaregun_explode_1.wav"
#define SND_EXPL2 "weapons/flaregun/gunfire/flaregun_fire_1.wav"
#define SND_EXPL3 "animation/plane_engine_explode.wav"

#define PARTICLE_ONE "weapon_grenade_explosion"
#define PARTICLE_THR "weapon_grenade_explosion_shrapnel"
#define PARTICLE_FOU "weapon_grenade_sparks"
#define PARTICLE_FIF "gas_explosion_initialburst_blast"

bool isMapRunning = false;
bool bChargerCharging[MAXPLAYERS + 1];

ConVar l4d2_detonation_scale_damage, l4d2_detonation_scale_radius, 
l4d2_grenade_scale_damage, l4d2_grenade_scale_radius, 
l4d2_explode_scale_radius, l4d2_explode_scale_damage, 
explode_awp_scale_radius, explode_awp_scale_damage, explode_scout_scale_radius, explode_scout_scale_damage,
fire_awp_scale_radius, fire_awp_scale_damage, fire_scout_scale_radius, fire_scout_scale_damage;

public void OnMapStart()
{
	isMapRunning = true;
	setCleanSlate();
	
	L4D_PrecacheParticle(PARTICLE_ONE);
	L4D_PrecacheParticle(PARTICLE_THR);
	L4D_PrecacheParticle(PARTICLE_FOU);
	L4D_PrecacheParticle(PARTICLE_FIF);
	
	PrecacheSound(SND_EXPL1, false);
	PrecacheSound(SND_EXPL2, false);
	PrecacheSound(SND_EXPL2, false);
}

public void OnMapEnd()
{
	isMapRunning = false;
}

public void OnPluginStart()
{
	l4d2_detonation_scale_radius = CreateConVar("l4d2_detonation_scale_radius","150", "Sets Explosions radius", FCVAR_NOTIFY);
	l4d2_detonation_scale_damage = CreateConVar("l4d2_detonation_scale_damage","720.0", "Explosions force as damage", FCVAR_NOTIFY);
	l4d2_grenade_scale_radius = CreateConVar("l4d2_grenade_scale_radius","100", "Sets Grenade Launcher explosion radius", FCVAR_NOTIFY);
	l4d2_grenade_scale_damage = CreateConVar("l4d2_grenade_scale_damage","450.0", "Grenade Launcher explosion damage", FCVAR_NOTIFY);
	l4d2_explode_scale_radius = CreateConVar("l4d2_explode_scale_radius","200", "Fuel Barrel explosion radius", FCVAR_NOTIFY);
	l4d2_explode_scale_damage = CreateConVar("l4d2_explode_scale_damage","720.0", "Fuel Barrel explosion damage", FCVAR_NOTIFY);
	
	explode_awp_scale_radius = CreateConVar("explode_awp_scale_radius","155.0", "Awp explosion radius ", FCVAR_NOTIFY);
	explode_awp_scale_damage = CreateConVar("explode_awp_scale_damage","954.0", "Awp explosion damage", FCVAR_NOTIFY);
	explode_scout_scale_radius = CreateConVar("explode_scout_scale_radius","155.0", "Scout explosion radius", FCVAR_NOTIFY);
	explode_scout_scale_damage = CreateConVar("explode_scout_scale_damage","756.0", "Scout explosion damage", FCVAR_NOTIFY);
	
	fire_awp_scale_radius = CreateConVar("fire_awp_scale_radius","155.0", "Awp fire explosion radius ", FCVAR_NOTIFY);
	fire_awp_scale_damage = CreateConVar("fire_awp_scale_damage","954.0", "Awp fire explosion damage", FCVAR_NOTIFY);
	fire_scout_scale_radius = CreateConVar("fire_scout_scale_radius","155.0", "Scout fire explosion radius", FCVAR_NOTIFY);
	fire_scout_scale_damage = CreateConVar("fire_scout_scale_damage","756.0", "Scout fire explosion damage", FCVAR_NOTIFY);
	
	HookEvent("bullet_impact", Event_Bullet_Impact, EventHookMode_Pre);
	HookEvent("charger_charge_start", ChargeStart_Event, EventHookMode_Post);
	HookEvent("charger_charge_end", ChargeEnd_Event, EventHookMode_Post);
	HookEvent("round_start", RoundStart_Event, EventHookMode_PostNoCopy);
}

public Action Event_Bullet_Impact(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(GetEventInt(event, "userid")); // Get the player who shooted
	
	if (!IsValidAliveClient(client))
		return Plugin_Continue;
		
	int weapon = GetEntPropEnt(client, Prop_Send, "m_hActiveWeapon");
	char class[64];
	
	if (weapon == -1)
		return Plugin_Continue;
		
	GetEntityClassname(weapon, class, sizeof(class));
	if(StrEqual(class, "weapon_sniper_awp") || StrEqual(class, "weapon_sniper_scout"))
	{
		int type = GetEntProp(weapon, Prop_Send, "m_upgradeBitVec");
		
		if( type & TYPE_EXPLO )
		{
			if (IsUsingMountedWeapon(client))
				return Plugin_Continue;
			
			float vPos[3];
			vPos[0] = GetEventFloat(event, "x");
			vPos[1] = GetEventFloat(event, "y");
			vPos[2] = GetEventFloat(event, "z");
			
			// Create an env_explosion
			int explode = CreateEntityByName("env_explosion");
			TeleportEntity(explode, vPos, NULL_VECTOR, NULL_VECTOR);
			if(!(StrEqual(class, "weapon_sniper_scout")))
			{
				DispatchKeyValueFloat(explode, "iMagnitude", explode_awp_scale_damage.FloatValue);
				DispatchKeyValueFloat(explode, "iRadiusOverride", explode_awp_scale_radius.FloatValue);
			}
			if(!(StrEqual(class, "weapon_sniper_awp")))
			{
				DispatchKeyValueFloat(explode, "iMagnitude", explode_scout_scale_damage.FloatValue);
				DispatchKeyValueFloat(explode, "iRadiusOverride", explode_scout_scale_radius.FloatValue);
			}
			
			SetEntPropEnt(explode, Prop_Data, "m_hInflictor", client); // Make the player who created the env_explosion the owner of it
			SetEntPropEnt(explode, Prop_Send, "m_hOwnerEntity", client);
			
			//DispatchKeyValue(explode, "rendermode", "5");
			DispatchKeyValue(explode, "spawnflags", "192"); // Random orientation
			DispatchKeyValue(explode, "fireballsprite", "sprites/zerogxplode.spr");
			
			DispatchSpawn(explode);
			
			SetVariantString("OnUser1 !self:Explode::0.00:1");	// Add a delay to allow explosion effect to be visible
			
			AcceptEntityInput(explode, "Addoutput");
			AcceptEntityInput(explode, "FireUser1");
			
			SetVariantString("OnUser2 !self:Kill::0.2:1"); // Add a delay to allow explosion effect to be visible
			
			AcceptEntityInput(explode, "Addoutput");
			AcceptEntityInput(explode, "FireUser2");
			
			switch (GetRandomInt(1,3))
			{
				case 1: EmitAmbientSound(SND_EXPL1, vPos);
				case 2: EmitAmbientSound(SND_EXPL2, vPos);
				case 3: EmitAmbientSound(SND_EXPL2, vPos);
			}
		}
		
		if( type & TYPE_FIRES )
		{
			if (IsUsingMountedWeapon(client))
				return Plugin_Continue;
			
			float vPos[3];
			vPos[0] = GetEventFloat(event, "x");
			vPos[1] = GetEventFloat(event, "y");
			vPos[2] = GetEventFloat(event, "z");
			
			int entity = CreateEntityByName("env_explosion");
			TeleportEntity(entity, vPos, NULL_VECTOR, NULL_VECTOR);
			if(!(StrEqual(class, "weapon_sniper_scout")))
			{
				DispatchKeyValueFloat(entity, "iMagnitude", fire_awp_scale_damage.FloatValue);
				DispatchKeyValueFloat(entity, "iRadiusOverride", fire_awp_scale_radius.FloatValue);
			}
			
			if(!(StrEqual(class, "weapon_sniper_awp")))
			{
				DispatchKeyValueFloat(entity, "iMagnitude", fire_scout_scale_damage.FloatValue);
				DispatchKeyValueFloat(entity, "iRadiusOverride", fire_scout_scale_radius.FloatValue);
			}
			
			SetEntPropEnt(entity, Prop_Data, "m_hInflictor", client);
			SetEntPropEnt(entity, Prop_Send, "m_hOwnerEntity", client);
			
			DispatchKeyValue(entity, "spawnflags", "748");
			
			SetVariantString("OnUser1 !self:Explode::0.00:1");	// Add a delay to allow explosion effect to be visible
			
			AcceptEntityInput(entity, "Addoutput");
			AcceptEntityInput(entity, "FireUser1");
			
			vShowParticle(vPos, PARTICLE_ONE);
			vShowParticle5(vPos, PARTICLE_FIF);
			vShowParticle4(vPos, PARTICLE_FOU);
			vShowParticle3(vPos, PARTICLE_THR);
			
			SetVariantString("OnUser2 !self:Kill::0.2:1"); // Add a delay to allow explosion effect to be visible
			
			AcceptEntityInput(entity, "Addoutput");
			AcceptEntityInput(entity, "FireUser2");
			
			switch (GetRandomInt(1,3))
			{
				case 1: EmitAmbientSound(SND_EXPL1, vPos);
				case 2: EmitAmbientSound(SND_EXPL2, vPos);
				case 3: EmitAmbientSound(SND_EXPL2, vPos);
			}
			
			for (int t = 1; t <= 2048; t++)
			{
				if (!IsValidEntity(t))
					continue;
			
				float fTPos[3];
				if (bGetInfected(t))
				{
					GetEntPropVector(t, Prop_Send, "m_vecOrigin", fTPos);
					float fTDistance = GetVectorDistance(vPos, fTPos);
					
					if (fTDistance < 500.0)
					{
						if (IsVisibleTo(vPos, fTPos))
						{
							IgniteEntity(t, 10.0, false);
						}
					}
				}
				if(IsInfected(t))
				{
					GetEntPropVector(t, Prop_Send, "m_vecOrigin", fTPos);
					float fTDistance = GetVectorDistance(vPos, fTPos);
					
					if (fTDistance < 500.0)
					{
						if (IsVisibleTo(vPos, fTPos))
						{
							IgniteEntity(t, 10.0, true);
						}
					}
				}
			}
		}
	}

	return Plugin_Continue;
}

bool bGetInfected(int entity)
{
	char sName[32];
	GetEntityClassname(entity, sName, sizeof sName);
	if(StrEqual(sName, "infected"))
	{
		return true;
	}
	
	if(StrEqual(sName, "witch"))
	{
		return true;
	}
	
	return false;
}

static bool IsVisibleTo(const float position[3], const float targetposition[3])
{
	float vAngles[3], vLookAt[3];
	
	MakeVectorFromPoints(position, targetposition, vLookAt);
	GetVectorAngles(vLookAt, vAngles);
	
	Handle hTrace = TR_TraceRayFilterEx(position, vAngles, MASK_SHOT, RayType_Infinite, _TraceFilter);
	
	bool isVisible = false;
	if (TR_DidHit(hTrace))
	{
		float vStart[3];
		TR_GetEndPosition(vStart, hTrace);
		
		if ((GetVectorDistance(position, vStart, false) + 75.0) >= GetVectorDistance(position, targetposition))
		{
			isVisible = true; 
		}
	}
	
	delete hTrace;
	
	return isVisible;
}

bool _TraceFilter(int entity, int contentsMask)
{
	if (!entity || entity <= MaxClients || !IsValidEntity(entity))
	{
		return false;
	}
	return true;
}

bool IsInfected(int client)
{
	if (client > 0 && client <= MaxClients && IsClientInGame(client))
	{
		return true;
	}
	return false;
}

void vShowParticle(const float fPos[3], const char[] particlename)
{
	int particle = CreateEntityByName("info_particle_system");
	if(particle != -1)
	{
		TeleportEntity(particle, fPos, NULL_VECTOR, NULL_VECTOR);
		DispatchKeyValue(particle, "effect_name", particlename);
		DispatchSpawn(particle);
		ActivateEntity(particle);
		AcceptEntityInput(particle, "start");

		SetVariantString("OnUser1 !self:Kill::0.5:1");
		AcceptEntityInput(particle, "AddOutput");
		AcceptEntityInput(particle, "FireUser1"); 
	}
}

void vShowParticle3(const float fPos[3], const char[] particlename)
{
	int particle = CreateEntityByName("info_particle_system");
	if(particle != -1)
	{
		TeleportEntity(particle, fPos, NULL_VECTOR, NULL_VECTOR);
		DispatchKeyValue(particle, "effect_name", particlename);
		DispatchSpawn(particle);
		ActivateEntity(particle);
		AcceptEntityInput(particle, "start");

		SetVariantString("OnUser1 !self:Kill::0.5:1");
		AcceptEntityInput(particle, "AddOutput");
		AcceptEntityInput(particle, "FireUser1"); 
	}
}

void vShowParticle4(const float fPos[3], const char[] particlename)
{
	int particle = CreateEntityByName("info_particle_system");
	if(particle != -1)
	{
		TeleportEntity(particle, fPos, NULL_VECTOR, NULL_VECTOR);
		DispatchKeyValue(particle, "effect_name", particlename);
		DispatchSpawn(particle);
		ActivateEntity(particle);
		AcceptEntityInput(particle, "start");

		SetVariantString("OnUser1 !self:Kill::0.4:1");
		AcceptEntityInput(particle, "AddOutput");
		AcceptEntityInput(particle, "FireUser1"); 
	}
}

void vShowParticle5(const float fPos[3], const char[] particlename)
{
	int particle = CreateEntityByName("info_particle_system");
	if(particle != -1)
	{
		TeleportEntity(particle, fPos, NULL_VECTOR, NULL_VECTOR);
		DispatchKeyValue(particle, "effect_name", particlename);
		DispatchSpawn(particle);
		ActivateEntity(particle);
		AcceptEntityInput(particle, "start");

		SetVariantString("OnUser1 !self:Kill::0.3:1");
		AcceptEntityInput(particle, "AddOutput");
		AcceptEntityInput(particle, "FireUser1"); 
	}
}

public Action ChargeStart_Event(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(GetEventInt(event, "userid"));
	
	bChargerCharging[client] = true;
	return Plugin_Continue;
}

public Action ChargeEnd_Event(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(GetEventInt(event, "userid"));

	bChargerCharging[client] = false;
	return Plugin_Continue;
}

public void RoundStart_Event(Event event, const char[] name, bool dontBroadcast)
{
	setCleanSlate();
}

public void OnEntityDestroyed(int entity)
{
	if(isMapRunning && entity != -1)
	{
		for(int target = 1; target <= 9; target++)
		{
			char classname[64];
			GetEntityClassname(entity, classname, 64);
			if (StrEqual(classname, "grenade_launcher_projectile", false))
			{
				int client = GetEntPropEnt(entity, Prop_Send, "m_hThrower");
				
				if (IsValidAliveClient(client))
				{
					float pos[3];
					GetEntPropVector(entity, Prop_Send, "m_vecOrigin", pos); 
					
					int explosion = CreateEntityByName("point_hurt");
					TeleportEntity(explosion, pos, NULL_VECTOR, NULL_VECTOR);
					DispatchKeyValueFloat(explosion, "Damage", l4d2_grenade_scale_damage.FloatValue);
					DispatchKeyValueFloat(explosion, "DamageRadius", l4d2_grenade_scale_radius.FloatValue);
					DispatchKeyValue(explosion, "DamageType", "0");
					DispatchSpawn(explosion);
					AcceptEntityInput(explosion, "Hurt");
					SetVariantString("OnUser1 !self:Kill::0.2:1");
					
					AcceptEntityInput(explosion, "Addoutput");
					AcceptEntityInput(explosion, "FireUser1");
					
					if(TankClient(target))
					{
						float fDistance;
						float pos2[3];
						
						GetClientAbsOrigin(target, pos2);
						fDistance = GetVectorDistance(pos, pos2);
					
						if (fDistance <= 90.0)
						{
							int random = GetRandomInt(1, 15);
							if (random == 1)
							{
								L4D_StaggerPlayer(target, entity, pos);
							}
						}
					}
				}
			}
			
			else if (StrEqual(classname, "pipe_bomb_projectile", false))
			{
				float pos[3];
				GetEntPropVector(entity, Prop_Send, "m_vecOrigin", pos); 
				
				int explosion = CreateEntityByName("point_hurt");
				TeleportEntity(explosion, pos, NULL_VECTOR, NULL_VECTOR);
				DispatchKeyValueFloat(explosion, "Damage", l4d2_detonation_scale_damage.FloatValue);
				DispatchKeyValueFloat(explosion, "DamageRadius", l4d2_detonation_scale_radius.FloatValue);
				DispatchKeyValue(explosion, "DamageType", "0");
				DispatchSpawn(explosion);
				
				AcceptEntityInput(explosion, "Hurt");
				SetVariantString("OnUser1 !self:Kill::0.2:1");
				
				AcceptEntityInput(explosion, "Addoutput");
				AcceptEntityInput(explosion, "FireUser1");
			}
			
			else if (StrEqual(classname, "prop_fuel_barrel", false))
			{
				float pos[3];
				GetEntPropVector(entity, Prop_Send, "m_vecOrigin", pos); 
			
				int explosion = CreateEntityByName("point_hurt");
				TeleportEntity(explosion, pos, NULL_VECTOR, NULL_VECTOR);
				DispatchKeyValueFloat(explosion, "Damage", l4d2_explode_scale_damage.FloatValue);
				DispatchKeyValueFloat(explosion, "DamageRadius", l4d2_explode_scale_radius.FloatValue);
				DispatchKeyValue(explosion, "DamageType", "0");
				DispatchSpawn(explosion);
				
				AcceptEntityInput(explosion, "Hurt");
				SetVariantString("OnUser1 !self:Kill::0.2:1");
				
				AcceptEntityInput(explosion, "Addoutput");
				AcceptEntityInput(explosion, "FireUser1");
			}
		}
	}
}

public void OnClientPostAdminCheck(int client)
{
	SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamage);
	SDKHook(client, SDKHook_OnTakeDamage, OnTakeDamageRifle);
}

public void OnClientDisconnect(int client)
{
	SDKUnhook(client, SDKHook_OnTakeDamage, OnTakeDamage);
	SDKUnhook(client, SDKHook_OnTakeDamage, OnTakeDamageRifle);
}

public Action OnTakeDamage(int victim, int &attacker, int &inflictor, float &damage, int &damagetype)
{
	if (TankClient(victim))
	{
		char name[64];
		GetEdictClassname(inflictor, name, sizeof(name));
		if (StrEqual(name, "point_hurt"))
		{
			damage = 0.0;
			return Plugin_Changed;
		}
		
		if (StrEqual(name, "grenade_launcher_projectile"))
		{
			damage *= 0.7;
			return Plugin_Changed;
		}
	}
	
	else if (IsSurvivor(attacker) && IsSurvivor(inflictor) && GetClientTeam(victim) == 2 && IsFakeClient(victim))
	{
		damage *= 0.1;
		return Plugin_Changed;
	}
	
	return Plugin_Continue;
}

public Action OnTakeDamageRifle(int victim, int &attacker, int &inflictor, float &damage, int &damagetype)
{
	char sWeapon[36];
	
	if (!IsSurvivor(attacker)) 
		return Plugin_Continue;
		
	int sniper = GetEntPropEnt(attacker, Prop_Send, "m_hActiveWeapon");
	
	if (sniper == -1)
		return Plugin_Continue;
		
	GetEntityClassname(sniper, sWeapon, sizeof(sWeapon));
	
	if (StrEqual(sWeapon, "weapon_sniper_awp") || StrEqual(sWeapon, "weapon_sniper_scout"))
	{
		int type = GetEntProp(sniper, Prop_Send, "m_upgradeBitVec");
		if( type & TYPE_EXPLO )
		{
			// Get the chance of stunning the infected based on the zombie
			if(TankClient(victim))
			{
				float r=GetRandomFloat(0.0, 100.0); 
				if(r<85)
				{
					damage *= 1.3;
					damagetype = 0;	// Set Damagetype to generic to stop stunning
					return Plugin_Changed;
				}
			}
			
			// the usual checks, only actual jockeys
			else if (victim > 0 && victim <= MaxClients && GetClientTeam(victim) == 3 && L4D2_GetPlayerZombieClass(victim) == L4D2ZombieClass_Charger)
			{
				if (bChargerCharging[victim]==true)
				{
					damage *= 6.990;
					return Plugin_Changed;
				}
			}
		}
	}
	else
	{
		if (StrEqual(sWeapon, "weapon_smg") || 
		StrEqual(sWeapon, "weapon_smg_mp5") || 
		StrEqual(sWeapon, "weapon_smg_silenced") ||
		StrEqual(sWeapon, "weapon_pumpshotgun") || 
		StrEqual(sWeapon, "weapon_autoshotgun") || 
		StrEqual(sWeapon, "weapon_shotgun_spas") || 
		StrEqual(sWeapon, "weapon_shotgun_chrome") ||
		StrEqual(sWeapon, "weapon_rifle") || 
		StrEqual(sWeapon, "weapon_rifle_ak47") || 
		StrEqual(sWeapon, "weapon_rifle_desert") || 
		StrEqual(sWeapon, "weapon_rifle_sg552") ||
		StrEqual(sWeapon, "weapon_rifle_m60") || 
		StrEqual(sWeapon, "weapon_grenade_launcher") || 
		StrEqual(sWeapon, "weapon_sniper_military") || 
		StrEqual(sWeapon, "weapon_hunting_rifle"))
		{
			int type = GetEntProp(sniper, Prop_Send, "m_upgradeBitVec");
			
			if( type & TYPE_EXPLO )
			{
				damage *= 1.90;
				return Plugin_Changed;
			}
			
			else if( type & TYPE_FIRES )
			{
				damage *= 1.86;
				return Plugin_Changed;
			}
		}
	}
	
	return Plugin_Continue;
}

void setCleanSlate()
{
	for (int h = 1; h <= MaxClients; h++)
	{
		bChargerCharging[h] = false;
	}
}

bool IsSurvivor(int client)
{
	if (client > 0 && client <= MaxClients && IsClientInGame(client) && GetClientTeam(client) == 2)
	{
		return true;
	}
	return false;
}

stock bool IsValidAliveClient(int iClient)
{
	if (iClient <= 0) 
	{
		return false;
	}
	
	if (iClient > MaxClients) 
	{
		return false;
	}
	
	if(!IsClientInGame(iClient))
	{
		return false;
	}
	
	if (GetClientTeam(iClient) != 2) 
	{
		return false;
	}
	
	if(IsFakeClient(iClient))
	{
		return false;
	}
	
	return true;
}

bool IsUsingMountedWeapon(int client)
{
	if (GetEntProp(client, Prop_Send, "m_usingMountedWeapon") == 1)
		return true;
		
	return false;
}

bool TankClient(int client)
{
	if (IsValidClient(client) && GetClientTeam(client) == 3 && L4D2_GetPlayerZombieClass(client) == L4D2ZombieClass_Tank)
	{
		return true;
	}
	
	return false;
}

bool IsValidClient(int client)
{
	if (client <= 0)
		return false;
		
	if (client > MaxClients)
		return false;
		
	if (!IsClientInGame(client))
		return false;

	return true;
}
