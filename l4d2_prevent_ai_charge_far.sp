/**
 * [L4D2] Prevent AI Charge (FAR experiment)
 *
 * Same as l4d2_prevent_ai_charge.sp, but a clear straight path lets the charger start its charge from far away
 * (FAR_CHARGE_CHANCE) instead of only at close range. Experimental, not the VScript behaviour.
 *
 * SourceMod port of the VScript "PreventAICharge" by Solved/Devlos (Timonenluca)(https://steamcommunity.com/sharedfiles/filedetails/?id=2987835896).
 *
 * What it does for AI (bot) Chargers:
 *   - keeps the charger aimed at its target (snap aim) before / during a charge
 *   - blocks the charge button when the charge direction leads towards a "deadly" nav area
 *     (big height drop or dead end next to the charger / next to the target)
 *   - forces a charge / punch at point-blank range
 *
 * Requirements: SourceMod 1.12+, Actions extension, Left4DHooks.
 *
 * How it is built:
 *   - a repeating timer (every 0.11s, same as the VScript think) evaluates every AI charger and caches
 *     the decision: block / press attack / press attack2
 *   - OnPlayerRunCmd applies the cached decision to the bot's buttons
 *     (replaces m_afButtonDisabled / m_afButtonForced + DoEntFire)
 *   - Actions: the game's own "ChargerChargeAtVictim" action is cancelled at its start while the
 *     cached decision says "block", so the AI does not even try to start the charge
 */

#pragma semicolon 1
#pragma newdecls required

#include <sourcemod>
#include <sdktools>
#include <left4dhooks>
#include <actions>

#define PLUGIN_VERSION		"1.0"

#define TEAM_INFECTED		3
#define ZC_CHARGER			6

#define THINK_INTERVAL		0.11
#define TRACE_MASK			33570827	// same mask as the VScript
#define DEADLY_Z_DELTA		180.0		// height difference that counts as a deadly drop
#define CHARGE_RANGE		960.0		// distance used for the "charge chance"
#define NAV_MAX_NEIGHBOURS	64
#define FAR_CHARGE_CHANCE	20.0		// forced charge starts when chance > this (20 = about 768 units; the VScript used 75 = about 240 units; chance is 0 beyond 960)
#define FAR_MAX_SLOPE		0.6			// forced charge only when |height difference| / distance <= this (0.6 = about 31 degrees). Steep stairs or a target above a ledge are not charged at
#define BLOCK_COOLDOWN		0.3			// while a charge is blocked the ability is kept "not ready" for this long (refreshed every think)
#define STUCK_TIME			0.1			// blocked and not moving for this long = the charger is stuck (no walkable way to the target)
#define STUCK_MOVE_DIST		48.0		// moved less than this during STUCK_TIME = "not moving"
#define RELEASE_TIME		3.0			// how long a stuck charger is allowed to use its charge
#define MELEE_RANGE			120.0		// closer than this the AI punches by itself: no aim snaps, no forced button presses
#define WALK_STEP			48.0		// distance between the ground samples of the "direct path" check
#define WALK_MAX_SAMPLES	40
#define WALK_MAX_STEP_UP	48.0		// highest step the line may climb between two samples (stairs, curbs)
#define WALK_MAX_DROP		64.0		// deepest drop between two samples; more than that = gap / ledge

ConVar g_cvEnable;
ConVar g_cvActions;
ConVar g_cvPathCheck;
ConVar g_cvResetAirborne;
ConVar g_cvTargetDir;
ConVar g_cvBlockBoth;
ConVar g_cvDebug;

ArrayList g_aAdjacent;
char g_sCrumbPath[PLATFORM_MAX_PATH];

// cached decision per charger
bool g_bBlock[MAXPLAYERS + 1];
bool g_bPressAttack[MAXPLAYERS + 1];
bool g_bPressAttack2[MAXPLAYERS + 1];

// stuck detection
float g_flStuckSince[MAXPLAYERS + 1];
float g_vecStuckPos[MAXPLAYERS + 1][3];
float g_flReleaseUntil[MAXPLAYERS + 1];

// movement watch: a charger that stands still is left alone (no view snaps), so the AI can get itself out
float g_vecMovePos[MAXPLAYERS + 1][3];
float g_flMovedAt[MAXPLAYERS + 1];

// debug output throttle
int g_iDebugState[MAXPLAYERS + 1];
float g_flDebugNext[MAXPLAYERS + 1];

public Plugin myinfo =
{
	name		= "[L4D2] Prevent AI Charge",
	author		= "port of PreventAICharge by Solved/Devlos",
	description	= "AI Chargers do not charge into deadly drops, aim at the target and charge from far away when the path is clear (experimental)",
	version		= PLUGIN_VERSION,
	url			= ""
};

public void OnPluginStart()
{
	CreateConVar("paic_version", PLUGIN_VERSION, "Prevent AI Charge version", FCVAR_NOTIFY | FCVAR_DONTRECORD);

	g_cvEnable			= CreateConVar("paic_enable", "1", "Enable the plugin", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvActions			= CreateConVar("paic_actions", "1", "Cancel the game's ChargerChargeAtVictim action at its start while the charge is blocked (0 = only block the button)", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvPathCheck		= CreateConVar("paic_path_check", "1", "1 = allow a charge when the straight line to the target is walkable (ground traces, stairs included); 0 = never treat a deadly spot as walkable", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvResetAirborne	= CreateConVar("paic_reset_airborne", "0", "Reset the bot command (BOT_CMD_RESET) while the target has vertical velocity, like the VScript did", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvTargetDir		= CreateConVar("paic_target_dir", "0", "Direction of the target-side deadly check: 0 = like the VScript (mirrored yaw), 1 = charge direction (same as the charger), 2 = opposite direction (+180)", FCVAR_NOTIFY, true, 0.0, true, 2.0);
	g_cvBlockBoth		= CreateConVar("paic_block_both", "1", "1 = block the charge when the charger OR the target is in a deadly spot, 0 = like the VScript (when both are deadly the charge is allowed, and forced at point-blank)", FCVAR_NOTIFY, true, 0.0, true, 1.0);
	g_cvDebug			= CreateConVar("paic_debug", "0", "0 = off, 1 = print debug info to the server console, 2 = also write crash breadcrumbs to logs/paic_breadcrumbs.log before every nav native call", FCVAR_NOTIFY, true, 0.0, true, 2.0);

	AutoExecConfig(true, "l4d2_prevent_ai_charge");

	g_aAdjacent = new ArrayList();
	BuildPath(Path_SM, g_sCrumbPath, sizeof(g_sCrumbPath), "logs/paic_breadcrumbs.log");

	CreateTimer(THINK_INTERVAL, Timer_Think, _, TIMER_REPEAT);
}

public void OnPluginEnd()
{
	delete g_aAdjacent;
}

public void OnClientDisconnect(int client)
{
	ResetState(client);
}

void ResetState(int client)
{
	g_bBlock[client] = false;
	g_bPressAttack[client] = false;
	g_bPressAttack2[client] = false;
	g_flStuckSince[client] = 0.0;
	g_flReleaseUntil[client] = 0.0;
}

// ---------------------------------------------------------------------------------------------
// Actions
// ---------------------------------------------------------------------------------------------

public void OnActionCreated( BehaviorAction action, int actor, const char[] name, ActionId id )
{
	if ( g_cvDebug.BoolValue && actor > 0 && actor <= MaxClients && IsAiCharger(actor) )
		PrintToServer("[PAIC] charger %d action created: %s", actor, name);

	if ( strcmp(name, "ChargerChargeAtVictim") == 0 )
		action.OnStart = ChargerChargeAtVictim_OnStart;
}

public Action ChargerChargeAtVictim_OnStart( BehaviorAction action, int actor, BehaviorAction priorAction, ActionResult result )
{
	if ( !g_cvEnable.BoolValue || !g_cvActions.BoolValue )
		return Plugin_Continue;

	if ( actor < 1 || actor > MaxClients || !g_bBlock[actor] )
		return Plugin_Continue;

	if ( g_cvDebug.BoolValue )
		PrintToServer("[PAIC] charger %d: ChargerChargeAtVictim cancelled (deadly charge)", actor);

	// Done() only sets the result (it returns Plugin_Changed, the original OnStart would STILL run and its result would be discarded).
	// Plugin_Handled is what blocks the original OnStart, so the action really ends right away
	action.Done("PreventAICharge: deadly charge");
	return Plugin_Handled;
}

// ---------------------------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------------------------

public Action OnPlayerRunCmd(int client, int &buttons, int &impulse, float vel[3], float angles[3], int &weapon, int &subtype, int &cmdnum, int &tickcount, int &seed, int mouse[2])
{
	if ( !g_bBlock[client] && !g_bPressAttack[client] && !g_bPressAttack2[client] )
		return Plugin_Continue;

	if ( !g_cvEnable.BoolValue || !IsFakeClient(client) )
		return Plugin_Continue;

	bool changed = false;

	if ( g_bBlock[client] && (buttons & IN_ATTACK) )
	{
		buttons &= ~IN_ATTACK;
		changed = true;
	}

	// one tick pulse, like m_afButtonForced that was cleared 0.01s later
	if ( g_bPressAttack[client] )
	{
		g_bPressAttack[client] = false;
		buttons |= IN_ATTACK;
		changed = true;
	}

	if ( g_bPressAttack2[client] )
	{
		g_bPressAttack2[client] = false;
		buttons |= IN_ATTACK2;
		changed = true;
	}

	return changed ? Plugin_Changed : Plugin_Continue;
}

// ---------------------------------------------------------------------------------------------
// Think
// ---------------------------------------------------------------------------------------------

public Action Timer_Think( Handle timer )
{
	for ( int i = 1; i <= MaxClients; i++ )
	{
		if ( !g_cvEnable.BoolValue || !IsAiCharger(i) || GetEntityMoveType(i) == MOVETYPE_LADDER )
		{
			ResetState(i);
			continue;
		}

		ThinkCharger(i);
	}

	return Plugin_Continue;
}

void ThinkCharger( int client )
{
	g_bBlock[client] = false;

	int target = GetEntPropEnt(client, Prop_Send, "m_lookatPlayer");
	if ( target < 1 || target > MaxClients || !IsClientInGame(target) || !IsPlayerAlive(target) )
		return;

	int ability = GetEntPropEnt(client, Prop_Send, "m_customAbility");
	if ( ability <= MaxClients || !IsValidEntity(ability) )
		return;

	int pummelVictim = GetEntPropEnt(client, Prop_Send, "m_pummelVictim");
	int carryVictim = GetEntPropEnt(client, Prop_Send, "m_carryVictim");
	int chargeUsed = GetEntProp(ability, Prop_Send, "m_hasBeenUsed");
	bool isCharging = GetEntProp(ability, Prop_Send, "m_isCharging") != 0;

	// the target is in the air / on a ladder: let the AI drop its current command
	if ( g_cvResetAirborne.BoolValue )
	{
		float targetVel[3];
		GetEntPropVector(target, Prop_Data, "m_vecVelocity", targetVel);

		if ( targetVel[2] != 0.0 && GetFeatureStatus(FeatureType_Native, "L4D2_CommandABot") == FeatureStatus_Available )
			L4D2_CommandABot(client, 0, BOT_CMD_RESET);
	}

	// what does the charger look at?
	float eyePos[3], eyeAng[3];
	GetClientEyePosition(client, eyePos);
	GetClientEyeAngles(client, eyeAng);

	Handle trace = TR_TraceRayFilterEx(eyePos, eyeAng, TRACE_MASK, RayType_Infinite, TraceFilter_IgnoreSelf, client);
	if ( !TR_DidHit(trace) )
	{
		delete trace;
		return;
	}

	int hitEntity = TR_GetEntityIndex(trace);
	delete trace;

	bool hitTarget = (hitEntity == target);

	// The ray above only says "the target is visible". The charger's body is wider than a ray: at a corner, a railing or a prop
	// the ray passes but the charger does not. Aim snaps and forced charges need a clear path for the whole body.
	// walkable = the ground walk along the straight line works (sampled, slope/stairs aware).
	// The horizontal body hull alone fails on stairs (it hits the risers), so either one counts as a clear line.
	bool walkable = HasDirectPath(client, target);

	float origin[3], targetOrigin[3];
	GetClientAbsOrigin(client, origin);
	GetClientAbsOrigin(target, targetOrigin);
	float distance = GetVectorDistance(origin, targetOrigin);
	bool meleeRange = distance < MELEE_RANGE;

	if ( GetVectorDistance(origin, g_vecMovePos[client]) > 24.0 )
	{
		g_vecMovePos[client] = origin;
		g_flMovedAt[client] = GetGameTime();
	}
	bool standing = GetGameTime() - g_flMovedAt[client] > 0.5;

	// A free sweep through the air (up to a ledge, up a stairwell) is not a charge line: the charger runs on the floor.
	// So the body check alone only counts on the same level; with a height difference the floor walk must work.
	bool sameLevel = FloatAbs(targetOrigin[2] - origin[2]) <= WALK_MAX_STEP_UP;
	// same level: the whole body must fit (the walk check is only a thin ray and misses corners and posts).
	// different level (stairs): the body sweep hits the steps, so the floor walk decides
	bool clearLine = sameLevel ? HasClearBody(client, target) : walkable;
	// steepness of the line to the target: a far charge goes straight, so on a steep slope it runs into the steps / railing
	float slope = (distance > 1.0) ? FloatAbs(targetOrigin[2] - origin[2]) / distance : 0.0;
	bool gentle = slope <= FAR_MAX_SLOPE;

	float chance = 100.0 - (distance / CHARGE_RANGE * 100.0);
	if ( chance > 100.0 )
		chance = 100.0;
	else if ( chance < 0.0 )
		chance = 0.0;

	// time the charge needs to reach the target (2.5s per 960 units), truncated to 0.1s like the VScript did
	float chargeTime = (2.5 / CHARGE_RANGE) * distance;
	chargeTime = float(RoundToFloor(chargeTime * 10.0)) / 10.0;

	bool deadlySelf = IsDeadly(client, client, 1);
	bool deadlyTarget = IsDeadly(target, client, g_cvTargetDir.IntValue);

	// aim at the target (before the charge, or while charging when still far away)
	// only with a clear line: snapping the view at a target behind a corner sends the charge straight into the wall
	if ( carryVictim != target || pummelVictim != target )
	{
		if ( isCharging )
		{
			SetEntProp(ability, Prop_Send, "m_hasBeenUsed", 0);	// the game does not reset it after the first charge

			if ( clearLine && chance < 60.0 && chargeTime > 1.5 )
			{
				// steer only while the target is still ahead: after a dodge the charger must not turn around
				float ang[3], fwd[3], dir[3];
				GetClientEyeAngles(client, ang);
				GetAngleVectors(ang, fwd, NULL_VECTOR, NULL_VECTOR);
				SubtractVectors(targetOrigin, origin, dir);
				NormalizeVector(dir, dir);

				if ( GetVectorDotProduct(fwd, dir) > 0.8 )
					AimAt(client, target);
			}
		}
		else if ( clearLine && !meleeRange && !standing )
		{
			AimAt(client, target);
		}
	}

	bool deadlyAny = deadlySelf || deadlyTarget;
	bool deadlyBoth = deadlySelf && deadlyTarget;

	if ( deadlyAny )
	{
		// default: the charge is blocked whenever one of the two spots is deadly and the target cannot be reached directly.
		// paic_block_both 0 = VScript: when both are deadly the charge is allowed (and forced at point-blank)
		bool blockThis = g_cvBlockBoth.BoolValue ? true : !deadlyBoth;

		if ( blockThis && hitTarget && !walkable )
			g_bBlock[client] = true;

		if ( !g_cvBlockBoth.BoolValue && deadlyBoth && hitTarget && clearLine && chance > 90.0 )
			PressAbility(client, ability, chargeUsed, meleeRange);
	}
	// a walkable line makes the deadly spots along it irrelevant for the charge itself (stairs flag deadly on the target side)
	if ( walkable && gentle && !g_bBlock[client] && hitTarget && clearLine && chance > FAR_CHARGE_CHANCE )
		PressAbility(client, ability, chargeUsed, meleeRange);
	else if ( gentle && !deadlyAny && chance > FAR_CHARGE_CHANCE && hitTarget && clearLine )
	{
		PressAbility(client, ability, chargeUsed, meleeRange);
	}

	// A charger that is blocked and does not move (no walkable way to the target) would stand there forever.
	// After STUCK_TIME without moving it may use its charge for RELEASE_TIME. Not in melee range: there the AI punches.
	float time = GetGameTime();

	if ( time < g_flReleaseUntil[client] )
	{
		g_bBlock[client] = false;
		g_flStuckSince[client] = 0.0;
	}
	// only on the same level (the bridge case): releasing a charger below or above the target sends it into the steps
	else if ( g_bBlock[client] && !meleeRange && sameLevel )
	{
		if ( g_flStuckSince[client] == 0.0 || GetVectorDistance(origin, g_vecStuckPos[client]) > STUCK_MOVE_DIST )
		{
			g_flStuckSince[client] = time;
			g_vecStuckPos[client] = origin;
		}
		else if ( time - g_flStuckSince[client] >= STUCK_TIME )
		{
			g_flReleaseUntil[client] = time + RELEASE_TIME;
			g_flStuckSince[client] = 0.0;
			g_bBlock[client] = false;

			if ( g_cvDebug.BoolValue )
				PrintToServer("[PAIC] charger %d is stuck: charge allowed for %.0f s", client, RELEASE_TIME);
		}
	}
	else
	{
		g_flStuckSince[client] = 0.0;
	}

	// A blocked charge made the AI wait next to the survivor for about a second (it keeps pressing the masked button)
	// before it gave up and punched. With the ability on "cooldown" it punches right away, like after a used charge.
	if ( g_bBlock[client] )
		BlockAbilityFor(ability, BLOCK_COOLDOWN);

	// debug output: only when something changed, otherwise at most once every 2 seconds
	if ( g_cvDebug.BoolValue )
	{
		int state = (hitTarget ? 1 : 0) | (deadlySelf ? 2 : 0) | (deadlyTarget ? 4 : 0) | (g_bBlock[client] ? 8 : 0) | (g_bPressAttack[client] ? 16 : 0) | (g_bPressAttack2[client] ? 32 : 0);

		if ( state != g_iDebugState[client] || GetGameTime() >= g_flDebugNext[client] )
		{
			g_iDebugState[client] = state;
			g_flDebugNext[client] = GetGameTime() + 2.0;

			PrintToServer("[PAIC] charger %d target %d dist %.0f dz %.0f chance %.0f hit %d deadly self/target %d/%d block %d press %d/%d",
				client, target, distance, targetOrigin[2] - origin[2], chance, hitTarget, deadlySelf, deadlyTarget, g_bBlock[client], g_bPressAttack[client], g_bPressAttack2[client]);
		}
	}
}

/**
 * Can the charger's whole body move straight to the target? (player hull from the charger to the target, a little above the floor
 * so stairs and curbs do not count). Only the target itself may be hit, at the end.
 */
bool HasClearBody( int client, int target )
{
	float start[3], end[3], mins[3], maxs[3];

	GetClientAbsOrigin(client, start);
	GetClientAbsOrigin(target, end);
	GetClientMins(client, mins);
	GetClientMaxs(client, maxs);

	start[2] += 20.0;
	end[2] += 20.0;
	mins[2] = 0.0;
	maxs[2] -= 20.0;

	Handle trace = TR_TraceHullFilterEx(start, end, mins, maxs, MASK_PLAYERSOLID, TraceFilter_IgnoreSelf, client);
	bool clear = !TR_DidHit(trace) || TR_GetEntityIndex(trace) == target;
	delete trace;

	return clear;
}

/** Keep the ability "not ready" until now + time. Never shortens a longer real cooldown. */
void BlockAbilityFor( int ability, float time )
{
	float until = GetGameTime() + time;

	if ( GetEntPropFloat(ability, Prop_Send, "m_timestamp") < until )
	{
		SetEntPropFloat(ability, Prop_Send, "m_duration", time);
		SetEntPropFloat(ability, Prop_Send, "m_timestamp", until);
	}
}

void PressAbility( int client, int ability, int chargeUsed, bool meleeRange )
{
	// in melee range the AI punches by itself, forced presses there only get in its way
	if ( meleeRange )
		return;

	if ( chargeUsed == 0 )
	{
		// ask for a charge only when the ability is ready (m_timestamp = time it can be used again)
		if ( GetEntPropFloat(ability, Prop_Send, "m_timestamp") <= GetGameTime() )
			g_bPressAttack[client] = true;			// start the charge
	}
	else if ( chargeUsed == 1 )
	{
		g_bPressAttack2[client] = true;				// punch
	}
}

/**
 * Is the straight line from the charger to the target walkable?
 * The VScript asked the nav mesh for a path that is not longer than the straight distance, which is the same question.
 * L4D2_NavAreaBuildPath is NOT used: it crashes the server here (SIGSEGV inside NavAreaBuildPath, right at charger spawn).
 * Instead the line is sampled every WALK_STEP units: there must be floor under every sample (no gap / ledge),
 * no step higher than WALK_MAX_STEP_UP and nothing solid between two samples (wall, fence).
 */
bool HasDirectPath( int client, int target )
{
	if ( !g_cvPathCheck.BoolValue )
		return false;

	float start[3], end[3];
	GetClientAbsOrigin(client, start);
	GetClientAbsOrigin(target, end);

	float delta[3];
	SubtractVectors(end, start, delta);

	float length = SquareRoot(delta[0] * delta[0] + delta[1] * delta[1]);
	if ( length < 1.0 )
		return true;

	int steps = RoundToCeil(length / WALK_STEP);
	if ( steps > WALK_MAX_SAMPLES )
		return false;	// too far to be a "direct" charge anyway

	float previous[3];
	previous = start;

	for ( int i = 1; i <= steps; i++ )
	{
		float t = float(i) / float(steps);

		float point[3];
		point[0] = start[0] + delta[0] * t;
		point[1] = start[1] + delta[1] * t;
		point[2] = previous[2];

		// floor under the sample: start a little above the previous floor height and look down
		float top[3], bottom[3];
		top = point;
		bottom = point;
		top[2] += WALK_MAX_STEP_UP;
		bottom[2] -= WALK_MAX_DROP;

		Handle trace = TR_TraceRayFilterEx(top, bottom, MASK_PLAYERSOLID, RayType_EndPoint, TraceFilter_NoPlayers);

		bool floorFound = TR_DidHit(trace) && !TR_StartSolid(trace);
		if ( floorFound )
			TR_GetEndPosition(point, trace);

		delete trace;

		if ( !floorFound )
			return false;	// gap, ledge or the sample is inside a wall

		// nothing solid between the previous and the new sample (waist height)
		float from[3], to[3];
		from = previous;
		to = point;
		from[2] += 32.0;
		to[2] += 32.0;

		trace = TR_TraceRayFilterEx(from, to, MASK_PLAYERSOLID, RayType_EndPoint, TraceFilter_NoPlayers);
		bool blocked = TR_DidHit(trace);
		delete trace;

		if ( blocked )
			return false;	// wall, fence, glass

		previous = point;
	}

	// the walk followed the floor: it must have arrived at the target's height, not on a floor below / above it
	return FloatAbs(previous[2] - end[2]) <= WALK_MAX_STEP_UP;
}

/**
 * Is the nav area of "areaClient" deadly in the direction the charger is facing?
 * Deadly = one of the neighbour areas in that direction is more than DEADLY_Z_DELTA higher / lower than
 * the charger, or has no further neighbour in that direction (edge).
 *
 * VScript: PAICDevlos_IsDeadly(Aent, ent, inverse). "ent" was always the charger, "inverse" negated its yaw.
 * yawMode: see ApplyYawMode (the charger itself always uses 1)
 */
bool IsDeadly( int areaClient, int charger, int yawMode )
{
	Address area = GetAreaOf(areaClient);
	if ( area == Address_Null )
		return false;

	float origin[3], angles[3];
	GetClientAbsOrigin(charger, origin);
	GetClientAbsAngles(charger, angles);

	int direction = CompassToNavDirection(ApplyYawMode(angles[1], yawMode));

	// NOTE: the nav memory is read by this plugin (ReadNavNeighbours / NavAreaCenterZ), not with the left4dhooks natives:
	// on this server L4D_NavArea_GetAdjacentAreas returned the area itself instead of its neighbours (see the raw dump)
	g_aAdjacent.Clear();
	int count = ReadNavNeighbours(area, direction, g_aAdjacent);

	Crumb("IsDeadly: client %d area 0x%X dir %d yawMode %d neighbours %d", areaClient, view_as<int>(area), direction, yawMode, count);

	// No connection at all in the charge direction: the walkway ends there (void next to a bridge, ledge, wall).
	// The VScript's loop does not run in this case and returns false, but this is exactly the "charge off the bridge" situation,
	// so it counts as deadly (the earlier working build of this plugin did the same).
	if ( count == 0 )
		return true;

	for ( int i = 0; i < count; i++ )
	{
		Address neighbour = view_as<Address>(g_aAdjacent.Get(i));
		if ( !IsPlausibleAddress(neighbour) )
			continue;

		float neighbourZ = NavAreaCenterZ(neighbour);
		int further = ReadNavNeighbours(neighbour, direction);

		Crumb("IsDeadly:   neighbour %d = 0x%X centerZ %.0f (charger Z %.0f) further neighbours %d", i, view_as<int>(neighbour), neighbourZ, origin[2], further);

		if ( FloatAbs(neighbourZ - origin[2]) > DEADLY_Z_DELTA || further == 0 )
			return true;
	}

	return false;
}

/**
 * CNavArea::m_connect[direction], read by hand. Layout (verified with a raw dump on this server):
 *   area + 88 + 4 * direction  -> pointer to the list
 *   list + 0                   -> count
 *   list + 4 + 8 * i           -> neighbour area pointer, list + 8 + 8 * i -> connection length (float)
 * An empty direction points to a shared list with count 0.
 */
int ReadNavNeighbours( Address area, int direction, ArrayList list = null )
{
	if ( !IsPlausibleAddress(area) || direction < 0 || direction > 3 )
		return 0;

	Address ptr = int_to_address(LoadFromAddress(int_to_address(view_as<int>(area) + 88 + 4 * direction), NumberType_Int32));
	if ( !IsPlausibleAddress(ptr) )
		return 0;

	int count = LoadFromAddress(ptr, NumberType_Int32);
	if ( count <= 0 || count > NAV_MAX_NEIGHBOURS )
		return 0;

	if ( list != null )
	{
		for ( int i = 0; i < count; i++ )
			list.Push(LoadFromAddress(int_to_address(view_as<int>(ptr) + 4 + 8 * i), NumberType_Int32));
	}

	return count;
}

/** Z of CNavArea::m_center (same place left4dhooks reads it: area + 44 / 48 / 52) */
float NavAreaCenterZ( Address area )
{
	return view_as<float>(LoadFromAddress(int_to_address(view_as<int>(area) + 52), NumberType_Int32));
}

/**
 * Nav area under the client, asked from the nav mesh itself.
 * L4D_GetLastKnownArea (m_lastNavArea) is NOT used on purpose: that pointer can be stale or garbage
 * (new bots, right after a map change) and the L4D_NavArea_* / L4D_GetNavAreaCenter natives of left4dhooks
 * dereference it with a raw LoadFromAddress, which crashes the server with SIGSEGV.
 * L4D_GetNearestNavArea always returns a real area of the current nav mesh or 0.
 */
Address GetAreaOf( int client )
{
	float pos[3];
	GetClientAbsOrigin(client, pos);

	return view_as<Address>(L4D_GetNearestNavArea(pos, 300.0, false, false, false, GetClientTeam(client)));
}

/**
 * SourcePawn ints are signed, so a pointer like 0xEACF7380 is NEGATIVE and "ptr < 0x10000" would reject it.
 * Compare the upper 16 bits instead: only NULL and tiny values (< 0x10000) have them all zero.
 */
bool IsPlausibleAddress( Address address )
{
	return (view_as<int>(address) >> 16) != 0;
}

/** debug only: raw dump of CNavArea::m_connect[direction] (count + the dwords after it) */
stock void DumpAdjacency( Address area, int direction )
{
	if ( !IsPlausibleAddress(area) || direction < 0 || direction > 3 )
		return;

	Address ptr = int_to_address(LoadFromAddress(int_to_address(view_as<int>(area) + 88 + 4 * direction), NumberType_Int32));
	if ( !IsPlausibleAddress(ptr) )
	{
		Crumb("dump: area 0x%X dir %d list ptr 0x%X (empty)", view_as<int>(area), direction, view_as<int>(ptr));
		return;
	}

	int count = LoadFromAddress(ptr, NumberType_Int32);
	Crumb("dump: area 0x%X dir %d list ptr 0x%X count %d", view_as<int>(area), direction, view_as<int>(ptr), count);

	if ( count < 0 || count > 8 )
		return;

	for ( int i = 1; i <= count * 2 + 2; i++ )
		Crumb("dump:   +%d = 0x%X", 4 * i, LoadFromAddress(int_to_address(view_as<int>(ptr) + 4 * i), NumberType_Int32));
}

void Crumb( const char[] format, any ... )
{
	if ( g_cvDebug.IntValue < 2 )
		return;

	char buffer[256];
	VFormat(buffer, sizeof(buffer), format, 2);
	LogToFile(g_sCrumbPath, "%s", buffer);
}

/**
 * Yaw used for the direction check. 0 = mirrored (-yaw, what the VScript did for the target side),
 * 1 = unchanged (charge direction), 2 = opposite direction (+180)
 */
float ApplyYawMode( float yaw, int mode )
{
	switch ( mode )
	{
		case 0:		return -yaw;
		case 2:		return yaw + 180.0;
	}

	return yaw;
}

/**
 * Yaw -> nearest of 0,45,...,360 (ties go to the first one) -> nav direction.
 * Same table as the VScript: 270/315 = NORTH(0), 0/45/360 = EAST(1), 90 = SOUTH(2), 135/180/225 = WEST(3)
 */
int CompassToNavDirection( float yaw )
{
	yaw -= 360.0 * float(RoundToFloor(yaw / 360.0));

	int numbers[9] = { 0, 45, 90, 135, 180, 225, 270, 315, 360 };
	int closest = 0;
	float best = -1.0;

	for ( int i = 0; i < sizeof(numbers); i++ )
	{
		float difference = FloatAbs(float(numbers[i]) - yaw);

		if ( best < 0.0 || difference < best )
		{
			best = difference;
			closest = numbers[i];
		}
	}

	switch ( closest )
	{
		case 270, 315:			return 0;
		case 0, 45, 360:		return 1;
		case 90:				return 2;
		default:				return 3;	// 135, 180, 225
	}
}

void AimAt( int client, int target )
{
	float eyePos[3], origin[3], mins[3], maxs[3], center[3], direction[3], angles[3];

	GetClientEyePosition(client, eyePos);
	GetClientAbsOrigin(target, origin);
	GetClientMins(target, mins);
	GetClientMaxs(target, maxs);

	for ( int i = 0; i < 3; i++ )
		center[i] = origin[i] + (mins[i] + maxs[i]) * 0.5;

	SubtractVectors(center, eyePos, direction);
	GetVectorAngles(direction, angles);
	angles[2] = 0.0;

	TeleportEntity(client, NULL_VECTOR, angles, NULL_VECTOR);
}

bool IsAiCharger( int client )
{
	return IsClientInGame(client)
		&& IsFakeClient(client)
		&& GetClientTeam(client) == TEAM_INFECTED
		&& IsPlayerAlive(client)
		&& GetEntProp(client, Prop_Send, "m_zombieClass") == ZC_CHARGER
		&& !GetEntProp(client, Prop_Send, "m_isGhost");
}

public bool TraceFilter_NoPlayers( int entity, int contentsMask, any data )
{
	return entity > MaxClients;
}

public bool TraceFilter_IgnoreSelf( int entity, int contentsMask, any data )
{
	return entity != data;
}
