package backend.modchart;

import backend.modchart.ModchartData.ModchartProject;
import backend.modchart.ModchartData.ModchartTrack;

using StringTools;

class ModchartLuaExporter
{
	static final GLOBAL_MODS:Array<String> = [
		'swapSides', 'drunkSpeed', 'tipsySpeed',
		'rotateX', 'rotateY', 'rotateZ',
		'camHudX', 'camHudY', 'camHudAngle', 'camHudZoom', 'camHudAlpha',
		'camGameAngle', 'camGameZoom', 'camShake',
		'camFlash', 'cinematicBars', 'stageDim'
	];

	static final LANE_MODS:Array<String> = [
		'strumX', 'strumY', 'strumZ', 'strumAngle',
		'strumScaleX', 'strumScaleY', 'strumAlpha',
		'flip', 'invert', 'drunk', 'tipsy',
		'beat', 'confusion', 'orbit',
		'reverse', 'centered', 'direction'
	];

	static final MULT_GLOBAL_MODS:Array<String> = ['drunkSpeed', 'tipsySpeed', 'camHudAlpha'];
	static final MAX_GLOBAL_MODS:Array<String> = ['camShake', 'camFlash', 'cinematicBars', 'stageDim'];
	static final MULT_LANE_MODS:Array<String> = ['strumScaleX', 'strumScaleY', 'strumAlpha'];

	static function easeBody(name:String):String
	{
		return switch (name)
		{
			case 'linear': 'return t';
			case 'instant', 'step': 'return 1';
			case 'quadIn': 'return t*t';
			case 'quadOut': 'return 1-(1-t)*(1-t)';
			case 'quadInOut': 'return t<0.5 and 2*t*t or 1-((-2*t+2)^2)/2';
			case 'cubeIn': 'return t*t*t';
			case 'cubeOut': 'return 1-(1-t)^3';
			case 'cubeInOut': 'return t<0.5 and 4*t*t*t or 1-((-2*t+2)^3)/2';
			case 'quartIn': 'return t^4';
			case 'quartOut': 'return 1-(1-t)^4';
			case 'quartInOut': 'return t<0.5 and 8*t^4 or 1-((-2*t+2)^4)/2';
			case 'quintIn': 'return t^5';
			case 'quintOut': 'return 1-(1-t)^5';
			case 'quintInOut': 'return t<0.5 and 16*t^5 or 1-((-2*t+2)^5)/2';
			case 'sineIn': 'return 1-math.cos((t*PI)/2)';
			case 'sineOut': 'return math.sin((t*PI)/2)';
			case 'sineInOut': 'return -(math.cos(PI*t)-1)/2';
			case 'expoIn': 'return t==0 and 0 or 2^(10*t-10)';
			case 'expoOut': 'return t==1 and 1 or 1-2^(-10*t)';
			case 'expoInOut': 'if t==0 then return 0 elseif t==1 then return 1 elseif t<0.5 then return (2^(20*t-10))/2 else return (2-2^(-20*t+10))/2 end';
			case 'circIn': 'return 1-math.sqrt(math.max(0,1-t*t))';
			case 'circOut': 'return math.sqrt(math.max(0,1-(t-1)^2))';
			case 'circInOut': 'return t<0.5 and (1-math.sqrt(math.max(0,1-(2*t)^2)))/2 or (math.sqrt(math.max(0,1-(-2*t+2)^2))+1)/2';
			case 'backIn': 'local c=1.70158 return (c+1)*t*t*t-c*t*t';
			case 'backOut': 'local c=1.70158 return 1+(c+1)*(t-1)^3+c*(t-1)^2';
			case 'backInOut': 'local c=1.70158*1.525 if t<0.5 then return ((2*t)^2*((c+1)*2*t-c))/2 else return (((2*t-2)^2*((c+1)*(t*2-2)+c))+2)/2 end';
			case 'elasticIn': 'if t<=0 or t>=1 then return t end return -(2^(10*t-10))*math.sin((t*10-10.75)*(2*PI/3))';
			case 'elasticOut': 'if t<=0 or t>=1 then return t end return (2^(-10*t))*math.sin((t*10-0.75)*(2*PI/3))+1';
			case 'elasticInOut': 'if t<=0 or t>=1 then return t end local c=(2*PI)/4.5 if t<0.5 then return -((2^(20*t-10))*math.sin((20*t-11.125)*c))/2 else return ((2^(-20*t+10))*math.sin((20*t-11.125)*c))/2+1 end';
			case 'bounceOut': 'local n,d=7.5625,2.75 if t<1/d then return n*t*t elseif t<2/d then t=t-1.5/d return n*t*t+0.75 elseif t<2.5/d then t=t-2.25/d return n*t*t+0.9375 else t=t-2.625/d return n*t*t+0.984375 end';
			case 'bounceIn': 'return 1-EASE.bounceOut(1-t)';
			case 'bounceInOut': 'return t<0.5 and (1-EASE.bounceOut(1-2*t))/2 or (1+EASE.bounceOut(2*t-1))/2';
			case 'smoothStepInOut': 'return t*t*(3-2*t)';
			case 'smootherStepInOut': 'return t*t*t*(t*(t*6-15)+10)';
			default: null;
		}
	}

	public static function exportHybridLua(proj:ModchartProject):String
	{
		if (proj == null) return '-- Empty modchart\n';

		var buf = new StringBuf();
		buf.add('-- ' + sanitizeComment(proj.name) + '\n');

		var luaTracks:Array<ModchartTrack> = [];
		var usedGlobal:Map<String, Bool> = new Map();
		var usedLane:Map<String, Bool> = new Map();
		var usedEase:Map<String, Bool> = new Map();
		var usedEaseList:Array<String> = [];
		var needsTargets = false;
		var needsAnyEase = false;

		for (tr in proj.tracks)
		{
			if (tr == null || tr.muted || tr.keyframes == null || tr.keyframes.length == 0) continue;
			var isG = GLOBAL_MODS.indexOf(tr.mod) >= 0;
			var isL = LANE_MODS.indexOf(tr.mod) >= 0;
			if (!isG && !isL) continue;

			luaTracks.push(tr);
			if (isG) usedGlobal.set(tr.mod, true);
			if (isL)
			{
				usedLane.set(tr.mod, true);
				if (tr.target != null && tr.target != '' && tr.target != 'all')
					needsTargets = true;
			}
			for (kf in tr.keyframes)
			{
				var e:String = (kf.ease != null && kf.ease.length > 0) ? kf.ease : 'quadOut';
				if (e == 'instant' || e == 'step') continue;
				if (easeBody(e) == null) e = 'quadOut';
				needsAnyEase = true;
				if (!usedEase.exists(e))
				{
					usedEase.set(e, true);
					usedEaseList.push(e);
				}
			}
		}

		// no standalone Lua tracks (e.g. empty or shaders/note-only modchart handled natively by Uli)
		if (luaTracks.length == 0)
		{
			appendProjectData(buf, proj);
			return buf.toString();
		}

		// drop drunkSpeed/tipsySpeed if their parent wave isn't active
		if (!usedLane.exists('drunk')) usedGlobal.remove('drunkSpeed');
		if (!usedLane.exists('tipsy')) usedGlobal.remove('tipsySpeed');

		var hasSwap:Bool = usedGlobal.exists('swapSides');
		var hasRotX:Bool = usedGlobal.exists('rotateX');
		var hasRotY:Bool = usedGlobal.exists('rotateY');
		var hasRotZ:Bool = usedGlobal.exists('rotateZ');
		var has3D = usedLane.exists('strumZ') || hasRotX || hasRotY || hasRotZ;

		var hasCamHudX:Bool = usedGlobal.exists('camHudX');
		var hasCamHudY:Bool = usedGlobal.exists('camHudY');
		var hasCamHudAngle:Bool = usedGlobal.exists('camHudAngle');
		var hasCamHudZoom:Bool = usedGlobal.exists('camHudZoom');
		var hasCamHudAlpha:Bool = usedGlobal.exists('camHudAlpha');
		var hasCamGameAngle:Bool = usedGlobal.exists('camGameAngle');
		var hasCamGameZoom:Bool = usedGlobal.exists('camGameZoom');
		var hasCamShake:Bool = usedGlobal.exists('camShake');
		var hasFlash:Bool = usedGlobal.exists('camFlash');
		var hasBars:Bool = usedGlobal.exists('cinematicBars');
		var hasDim:Bool = usedGlobal.exists('stageDim');
		var hasOverlays = hasFlash || hasBars || hasDim;

		var hasAnyLaneMod = false;
		for (k in usedLane.keys()) { hasAnyLaneMod = true; break; }

		var needsStrumLoop = hasAnyLaneMod || hasSwap || has3D;
		var needsX = hasSwap || usedLane.exists('strumX') || usedLane.exists('flip') || usedLane.exists('invert') || usedLane.exists('drunk') || usedLane.exists('beat') || usedLane.exists('orbit') || has3D;
		var needsY = usedLane.exists('strumY') || usedLane.exists('reverse') || usedLane.exists('centered') || usedLane.exists('tipsy') || usedLane.exists('orbit') || has3D;
		var needsAngle = usedLane.exists('strumAngle') || hasRotZ || usedLane.exists('confusion');
		var needsScaleX = usedLane.exists('strumScaleX') || has3D;
		var needsScaleY = usedLane.exists('strumScaleY') || has3D;
		var needsAlpha:Bool = usedLane.exists('strumAlpha');
		var needsDir:Bool = usedLane.exists('direction');
		var needsRev:Bool = usedLane.exists('reverse');
		var needsLaneSpacing = usedLane.exists('flip') || usedLane.exists('invert');
		var needsDownScroll = usedLane.exists('strumY') || needsRev || usedLane.exists('centered');
		var needsMiddleScroll = hasSwap || needsAlpha;
		var needsHudWH = hasSwap || usedLane.exists('centered') || has3D || hasBars;
		var needsBeatImpulse:Bool = usedLane.exists('beat');
		var needsPI = usedLane.exists('orbit') || needsBeatImpulse;

		if (usedEase.exists('bounceIn') || usedEase.exists('bounceInOut'))
		{
			if (!usedEase.exists('bounceOut'))
			{
				usedEase.set('bounceOut', true);
				usedEaseList.insert(0, 'bounceOut');
			}
		}
		for (e in usedEaseList)
		{
			if (e.startsWith('sine') || e.startsWith('elastic'))
				needsPI = true;
		}

		// minimal easing table (only referenced functions)
		if (needsPI) buf.add('local PI = math.pi\n');
		if (needsAnyEase && usedEaseList.length > 0)
		{
			buf.add('local EASE = {}\n');
			for (e in usedEaseList)
				buf.add('function EASE.' + e + '(t) ' + easeBody(e) + ' end\n');
			buf.add('\n');
		}

		buf.add('local TRACKS = {\n');
		for (tr in luaTracks)
		{
			var defVal:Float = ModchartData.getDefaultValue(tr.mod);
			buf.add('  {mod="' + escLua(tr.mod) + '"');
			if (needsTargets)
				buf.add(', target="' + escLua(tr.target != null ? tr.target : 'all') + '"');
			buf.add(', def=' + fmtNum(defVal) + ', kf={\n');
			for (kf in tr.keyframes)
			{
				var e:String = (kf.ease != null && kf.ease.length > 0) ? kf.ease : 'quadOut';
				buf.add('    {' + fmtNum(kf.beat) + ',' + fmtNum(kf.value) + ',' + fmtNum(kf.duration) + ',"' + escLua(e) + '"},\n');
			}
			buf.add('  }},\n');
		}
		buf.add('}\n\n');

		// only required state variables
		var usedGlobalList:Array<String> = [for (m in GLOBAL_MODS) if (usedGlobal.exists(m)) m];
		var usedLaneList:Array<String> = [for (m in LANE_MODS) if (usedLane.exists(m)) m];

		if (needsStrumLoop)
		{
			var baseDecls:Array<String> = [];
			if (needsX) baseDecls.push('basePX, baseOX = {}, {}');
			if (needsY) baseDecls.push('basePY, baseOY = {}, {}');
			if (needsScaleX) baseDecls.push('basePSX, baseOSX = {}, {}');
			if (needsScaleY) baseDecls.push('basePSY, baseOSY = {}, {}');
			if (needsAlpha) baseDecls.push('basePA, baseOA = {}, {}');
			for (d in baseDecls) buf.add('local ' + d + '\n');
			buf.add('local cols, captured = 4, false\n');
			if (needsLaneSpacing) buf.add('local laneSpacing = 112\n');
			if (needsDownScroll) buf.add('local baseDownScroll = false\n');
			if (needsMiddleScroll) buf.add('local baseMiddleScroll = false\n');
		}
		if (hasCamHudZoom) buf.add('local lastHudZoom = 0\n');
		if (hasCamGameZoom) buf.add('local lastGameZoom = 0\n');
		buf.add('\n');

		// evalTrack + optional helpers
		buf.add('local function evalTrack(tr, beat)\n');
		buf.add('  local kfs = tr.kf\n');
		buf.add('  local n = #kfs\n');
		buf.add('  if n == 0 then return tr.def end\n');
		buf.add('  if beat >= kfs[n][1] then return kfs[n][2] end\n');
		buf.add('  local i = 1\n');
		buf.add('  while i <= n and kfs[i][1] <= beat do i = i + 1 end\n');
		buf.add('  local nx = kfs[i]\n');
		buf.add('  local pv = (i > 1) and kfs[i - 1][2] or tr.def\n');
		buf.add('  local pb = (i > 1) and kfs[i - 1][1] or 0\n');
		buf.add('  if nx[4] == "instant" or nx[4] == "step" then return pv end\n');
		if (needsAnyEase && usedEaseList.length > 0)
		{
			buf.add('  local st = pb\n');
			buf.add('  if nx[3] > 0.0001 then\n');
			buf.add('    st = (i > 1) and math.max(pb, nx[1] - nx[3]) or math.max(0, nx[1] - nx[3])\n');
			buf.add('  elseif i == 1 then return tr.def end\n');
			buf.add('  if beat <= st then return pv end\n');
			buf.add('  local dur = nx[1] - st\n');
			buf.add('  if dur <= 0.0001 then return nx[2] end\n');
			buf.add('  local fn = EASE[nx[4]] or EASE.' + usedEaseList[0] + '\n');
			buf.add('  return pv + (nx[2] - pv) * fn((beat - st) / dur)\n');
		}
		else
		{
			buf.add('  return pv\n');
		}
		buf.add('end\n\n');

		if (needsTargets)
		{
			buf.add('local function matchesTarget(tgt, isP, lane)\n');
			buf.add('  if tgt == "all" or tgt == "" then return true end\n');
			buf.add('  if tgt == "player" then return isP end\n');
			buf.add('  if tgt == "opponent" then return not isP end\n');
			buf.add('  local p, idx = string.sub(tgt, 1, 2), tonumber(string.sub(tgt, 3))\n');
			buf.add('  return (p == "p:" and isP and idx == lane) or (p == "o:" and not isP and idx == lane)\n');
			buf.add('end\n\n');
		}
		if (needsBeatImpulse)
		{
			buf.add('local function beatImpulse(b)\n');
			buf.add('  local f = b - math.floor(b)\n');
			buf.add('  local s = (math.floor(b) % 2 == 0) and 1 or -1\n');
			buf.add('  local e = (f < 0.4) and math.sin((1 - f / 0.4) * PI * 0.5) or 0\n');
			buf.add('  return s * e * e\n');
			buf.add('end\n\n');
		}
		if (has3D)
		{
			buf.add('local function project3D(px, py, pz, cx, cy, rx, ry, rz)\n');
			buf.add('  local x, y, z, d2r = px - cx, py - cy, pz, 0.0174532925\n');
			buf.add('  if math.abs(rz) > 0.001 then local c,s=math.cos(rz*d2r),math.sin(rz*d2r) x,y=x*c-y*s,x*s+y*c end\n');
			buf.add('  if math.abs(rx) > 0.001 then local c,s=math.cos(rx*d2r),math.sin(rx*d2r) y,z=y*c-z*s,y*s+z*c end\n');
			buf.add('  if math.abs(ry) > 0.001 then local c,s=math.cos(ry*d2r),math.sin(ry*d2r) x,z=x*c+z*s,-x*s+z*c end\n');
			buf.add('  local p = 900 / math.max(120, 900 + z)\n');
			buf.add('  return cx + x * p, cy + y * p, p\n');
			buf.add('end\n\n');
		}

		// onCreatePost (only when needed)
		if (needsDownScroll || needsMiddleScroll || hasOverlays)
		{
			buf.add('function onCreatePost()\n');
			if (needsDownScroll) buf.add('  baseDownScroll = downscroll == true\n');
			if (needsMiddleScroll) buf.add('  baseMiddleScroll = middlescroll == true\n');
			if (hasDim)
				buf.add('  makeLuaSprite("uliMcDim", "", -200, -200); makeGraphic("uliMcDim", 1680, 1120, "000000"); setObjectCamera("uliMcDim", "camGame"); setScrollFactor("uliMcDim", 0, 0); setProperty("uliMcDim.alpha", 0); addLuaSprite("uliMcDim", true)\n');
			if (hasBars)
			{
				buf.add('  makeLuaSprite("uliMcBarT", "", -100, 0); makeGraphic("uliMcBarT", 1480, 1, "000000"); setObjectCamera("uliMcBarT", "camHUD"); setProperty("uliMcBarT.visible", false); addLuaSprite("uliMcBarT", true)\n');
				buf.add('  makeLuaSprite("uliMcBarB", "", -100, 720); makeGraphic("uliMcBarB", 1480, 1, "000000"); setObjectCamera("uliMcBarB", "camHUD"); setProperty("uliMcBarB.visible", false); addLuaSprite("uliMcBarB", true)\n');
			}
			if (hasFlash)
				buf.add('  makeLuaSprite("uliMcFlash", "", -100, -100); makeGraphic("uliMcFlash", 1480, 920, "FFFFFF"); setObjectCamera("uliMcFlash", "camHUD"); setProperty("uliMcFlash.alpha", 0); addLuaSprite("uliMcFlash", true)\n');
			buf.add('end\n\n');
		}

		// captureBaselines (only used properties)
		if (needsStrumLoop)
		{
			buf.add('local function captureBaselines()\n');
			buf.add('  if getSongPosition() < 0 then return false end\n');
			buf.add('  local pLen = getProperty("playerStrums.length") or 4\n');
			buf.add('  local oLen = getProperty("opponentStrums.length") or 4\n');
			buf.add('  if pLen <= 0 then return false end\n');
			buf.add('  cols = pLen\n');
			buf.add('  for i = 0, pLen - 1 do\n');
			if (needsX) buf.add('    basePX[i] = getPropertyFromGroup("playerStrums", i, "x")\n');
			if (needsY) buf.add('    basePY[i] = getPropertyFromGroup("playerStrums", i, "y")\n');
			if (needsScaleX) buf.add('    basePSX[i] = getPropertyFromGroup("playerStrums", i, "scale.x")\n');
			if (needsScaleY) buf.add('    basePSY[i] = getPropertyFromGroup("playerStrums", i, "scale.y")\n');
			if (needsAlpha) buf.add('    local pa = getPropertyFromGroup("playerStrums", i, "alpha") or 1; basePA[i] = (pa > 0.05) and pa or 1\n');
			buf.add('  end\n');
			if (needsAlpha) buf.add('  local defOA = baseMiddleScroll and 0.35 or 1\n');
			buf.add('  for i = 0, oLen - 1 do\n');
			if (needsX) buf.add('    baseOX[i] = getPropertyFromGroup("opponentStrums", i, "x")\n');
			if (needsY) buf.add('    baseOY[i] = getPropertyFromGroup("opponentStrums", i, "y")\n');
			if (needsScaleX) buf.add('    baseOSX[i] = getPropertyFromGroup("opponentStrums", i, "scale.x")\n');
			if (needsScaleY) buf.add('    baseOSY[i] = getPropertyFromGroup("opponentStrums", i, "scale.y")\n');
			if (needsAlpha) buf.add('    local oa = getPropertyFromGroup("opponentStrums", i, "alpha") or defOA; baseOA[i] = (oa > 0.05) and oa or defOA\n');
			buf.add('  end\n');
			if (needsLaneSpacing) buf.add('  if pLen >= 2 then laneSpacing = math.abs(basePX[1] - basePX[0]) end\n');
			buf.add('  captured = true\n');
			buf.add('  return true\n');
			buf.add('end\n\n');
		}

		// onUpdatePost (only used modifiers and formulas)
		buf.add('function onUpdatePost()\n');
		if (needsStrumLoop)
			buf.add('  if not captured and not captureBaselines() then return end\n');
		buf.add('  local beat = (curDecBeat ~= nil) and curDecBeat or ((curDecStep ~= nil) and (curDecStep / 4) or ((curStep ~= nil) and (curStep / 4) or ((getSongPosition() / 1000) * ((curBpm or 120) / 60))))\n');

		if (usedGlobalList.length > 0)
		{
			var gInits:Array<String> = [for (m in usedGlobalList) m + '=' + fmtNum(ModchartData.getDefaultValue(m))];
			buf.add('  local g = {' + gInits.join(', ') + '}\n');
		}
		if (hasAnyLaneMod)
		{
			var lInitStr = [for (m in usedLaneList) m + '=' + fmtNum(ModchartData.getDefaultValue(m))].join(',');
			buf.add('  local pL, oL = {}, {}\n');
			buf.add('  for i = 0, cols - 1 do pL[i]={' + lInitStr + '}; oL[i]={' + lInitStr + '} end\n');
		}

		buf.add('  for _, tr in ipairs(TRACKS) do\n');
		buf.add('    local v, m = evalTrack(tr, beat), tr.mod\n');
		if (usedGlobalList.length > 0 && hasAnyLaneMod)
		{
			buf.add('    if g[m] ~= nil then\n');
			emitGlobalAccum(buf, usedGlobalList, '      ');
			buf.add('    else\n');
			emitLaneAccum(buf, usedLaneList, needsTargets, '      ');
			buf.add('    end\n');
		}
		else if (usedGlobalList.length > 0)
		{
			emitGlobalAccum(buf, usedGlobalList, '    ');
		}
		else
		{
			emitLaneAccum(buf, usedLaneList, needsTargets, '    ');
		}
		buf.add('  end\n');

		if (needsHudWH)
			buf.add('  local hudW, hudH = screenWidth or 1280, screenHeight or 720\n');

		// fast path for swapSides-only modcharts
		if (hasSwap && !hasAnyLaneMod && !has3D)
		{
			buf.add('  local swapOff = baseMiddleScroll and 0 or (hudW * 0.5 * g.swapSides)\n');
			buf.add('  for i = 0, cols - 1 do\n');
			buf.add('    setPropertyFromGroup("opponentStrums", i, "x", baseOX[i] + swapOff)\n');
			buf.add('    setPropertyFromGroup("playerStrums", i, "x", basePX[i] - swapOff)\n');
			buf.add('  end\n');
		}
		else if (needsStrumLoop)
		{
			if (usedLane.exists('flip')) buf.add('  local halfSpan = (cols - 1) * 0.5\n');
			if (needsDownScroll)
			{
				buf.add('  local upY, downY = 50, hudH - 150\n');
				buf.add('  local stdBaseY = baseDownScroll and downY or upY\n');
				buf.add('  local baseRev = baseDownScroll and 1 or 0\n');
			}
			buf.add('  for side = 0, 1 do\n');
			buf.add('    local isP = (side == 1)\n');
			buf.add('    local grp = isP and "playerStrums" or "opponentStrums"\n');
			if (needsX) buf.add('    local bX = isP and basePX or baseOX\n');
			if (needsY) buf.add('    local bY = isP and basePY or baseOY\n');
			if (needsScaleX) buf.add('    local bSX = isP and basePSX or baseOSX\n');
			if (needsScaleY) buf.add('    local bSY = isP and basePSY or baseOSY\n');
			if (needsAlpha) buf.add('    local bA = isP and basePA or baseOA\n');
			if (hasAnyLaneMod) buf.add('    local arr = isP and pL or oL\n');
			buf.add('    for i = 0, cols - 1 do\n');
			if (hasAnyLaneMod) buf.add('      local lm = arr[i]\n');

			if (needsX)
			{
				var xExpr = 'bX[i]';
				if (usedLane.exists('strumX')) xExpr += ' + lm.strumX';
				if (usedLane.exists('flip')) xExpr += ' + ((halfSpan - i) * 2 * laneSpacing * lm.flip)';
				buf.add('      local x = ' + xExpr + '\n');
				if (usedLane.exists('invert'))
					buf.add('      if math.abs(lm.invert) > 0.0001 then x = x + ((i % 2 == 0) and 1 or -1) * laneSpacing * lm.invert end\n');
				if (hasSwap)
					buf.add('      if (not baseMiddleScroll) and math.abs(g.swapSides) > 0.0001 then x = x + (hudW * 0.5) * (isP and -1 or 1) * g.swapSides end\n');
			}
			if (needsY)
			{
				if (needsDownScroll)
				{
					buf.add('      local rev = ' + (needsRev ? 'baseRev + (1 - 2 * baseRev) * lm.reverse' : 'baseRev') + '\n');
					buf.add('      local ySign = baseDownScroll and -1 or 1\n');
					var yExpr = 'upY + (downY - upY) * rev + (bY[i] - stdBaseY)';
					if (usedLane.exists('strumY')) yExpr += ' + (lm.strumY * ySign)';
					buf.add('      local y = ' + yExpr + '\n');
					if (usedLane.exists('centered'))
						buf.add('      if math.abs(lm.centered) > 0.0001 then y = y + ((hudH * 0.5 - 56) - y) * lm.centered end\n');
				}
				else
				{
					buf.add('      local y = bY[i]\n');
				}
				if (usedLane.exists('tipsy'))
				{
					var tSpd = usedGlobal.exists('tipsySpeed') ? ' * g.tipsySpeed' : '';
					buf.add('      if math.abs(lm.tipsy) > 0.0001 then y = y + math.cos(beat * 1.8' + tSpd + ' + i * 1.4) * 32 * lm.tipsy end\n');
				}
			}
			if (usedLane.exists('drunk'))
			{
				var dSpd = usedGlobal.exists('drunkSpeed') ? ' * g.drunkSpeed' : '';
				buf.add('      if math.abs(lm.drunk) > 0.0001 then x = x + math.cos(beat * 1.6' + dSpd + ' + i * 0.75) * 44 * lm.drunk end\n');
			}
			if (usedLane.exists('beat'))
				buf.add('      if math.abs(lm.beat) > 0.0001 then x = x + beatImpulse(beat) * 60 * lm.beat end\n');
			if (usedLane.exists('orbit'))
				buf.add('      if math.abs(lm.orbit) > 0.0001 then local oa = beat * 1.5 + i * (2*PI/cols) x = x + math.cos(oa)*46*lm.orbit; y = y + math.sin(oa)*46*lm.orbit end\n');

			if (has3D)
			{
				var zArg = usedLane.exists('strumZ') ? 'lm.strumZ' : '0';
				var rxArg = hasRotX ? 'g.rotateX' : '0';
				var ryArg = hasRotY ? 'g.rotateY' : '0';
				var rzArg = hasRotZ ? 'g.rotateZ' : '0';
				var condParts:Array<String> = [];
				if (usedLane.exists('strumZ')) condParts.push('math.abs(lm.strumZ)>0.01');
				if (hasRotX) condParts.push('math.abs(g.rotateX)>0.001');
				if (hasRotY) condParts.push('math.abs(g.rotateY)>0.001');
				if (hasRotZ) condParts.push('math.abs(g.rotateZ)>0.001');
				buf.add('      local persp = 1\n');
				buf.add('      if ' + condParts.join(' or ') + ' then\n');
				buf.add('        local px, py, pp = project3D(x+56, y+56, ' + zArg + ', hudW*0.5, hudH*0.5, ' + rxArg + ', ' + ryArg + ', ' + rzArg + ')\n');
				buf.add('        x, y, persp = px-56, py-56, pp\n');
				buf.add('      end\n');
			}

			if (needsX) buf.add('      setPropertyFromGroup(grp, i, "x", x)\n');
			if (needsY) buf.add('      setPropertyFromGroup(grp, i, "y", y)\n');
			if (needsAngle)
			{
				var angParts:Array<String> = [];
				if (usedLane.exists('strumAngle')) angParts.push('lm.strumAngle');
				if (hasRotZ) angParts.push('g.rotateZ');
				if (usedLane.exists('confusion')) angParts.push('beat * 90 * lm.confusion');
				buf.add('      setPropertyFromGroup(grp, i, "angle", ' + angParts.join(' + ') + ')\n');
			}
			if (needsDir) buf.add('      setPropertyFromGroup(grp, i, "direction", 90 + lm.direction)\n');
			if (needsRev) buf.add('      setPropertyFromGroup(grp, i, "downScroll", rev >= 0.5)\n');
			if (needsAlpha) buf.add('      setPropertyFromGroup(grp, i, "alpha", math.max(0, math.min(1, bA[i] * lm.strumAlpha)))\n');
			if (needsScaleX)
			{
				var sxExpr = 'bSX[i]' + (usedLane.exists('strumScaleX') ? ' * lm.strumScaleX' : '') + (has3D ? ' * persp' : '');
				buf.add('      setPropertyFromGroup(grp, i, "scale.x", ' + sxExpr + ')\n');
			}
			if (needsScaleY)
			{
				var syExpr = 'bSY[i]' + (usedLane.exists('strumScaleY') ? ' * lm.strumScaleY' : '') + (has3D ? ' * persp' : '');
				buf.add('      setPropertyFromGroup(grp, i, "scale.y", ' + syExpr + ')\n');
			}
			buf.add('    end\n');
			buf.add('  end\n');
		}

		// camera & overlay writes (only what is used)
		if (hasCamHudX) buf.add('  setProperty("camHUD.x", g.camHudX)\n');
		if (hasCamHudY) buf.add('  setProperty("camHUD.y", g.camHudY)\n');
		if (hasCamHudAngle) buf.add('  setProperty("camHUD.angle", g.camHudAngle)\n');
		if (hasCamHudAlpha) buf.add('  setProperty("camHUD.alpha", math.max(0, math.min(1, g.camHudAlpha)))\n');
		if (hasCamHudZoom) buf.add('  if math.abs(g.camHudZoom - lastHudZoom) > 0.0001 then setProperty("camHUD.zoom", math.max(0.2, getProperty("camHUD.zoom") + (g.camHudZoom - lastHudZoom))); lastHudZoom = g.camHudZoom end\n');
		if (hasCamGameAngle) buf.add('  setProperty("camGame.angle", g.camGameAngle)\n');
		if (hasCamGameZoom) buf.add('  if math.abs(g.camGameZoom - lastGameZoom) > 0.0001 then setProperty("camGame.zoom", math.max(0.2, getProperty("camGame.zoom") + (g.camGameZoom - lastGameZoom))); lastGameZoom = g.camGameZoom end\n');
		if (hasCamShake) buf.add('  if g.camShake > 0.0005 then cameraShake("camGame", g.camShake, 0.08); cameraShake("camHUD", g.camShake * 0.75, 0.08) end\n');
		if (hasDim) buf.add('  setProperty("uliMcDim.alpha", math.max(0, math.min(1, g.stageDim)))\n');
		if (hasFlash) buf.add('  setProperty("uliMcFlash.alpha", math.max(0, math.min(1, g.camFlash)))\n');
		if (hasBars)
		{
			buf.add('  if g.cinematicBars > 0.5 then\n');
			buf.add('    setProperty("uliMcBarT.visible", true); setProperty("uliMcBarB.visible", true)\n');
			buf.add('    setProperty("uliMcBarT.scale.y", g.cinematicBars); updateHitbox("uliMcBarT"); setProperty("uliMcBarT.y", 0)\n');
			buf.add('    setProperty("uliMcBarB.scale.y", g.cinematicBars); updateHitbox("uliMcBarB"); setProperty("uliMcBarB.y", hudH - g.cinematicBars)\n');
			buf.add('  else setProperty("uliMcBarT.visible", false); setProperty("uliMcBarB.visible", false) end\n');
		}
		buf.add('end\n\n');

		appendProjectData(buf, proj);
		return buf.toString();
	}

	static function emitGlobalAccum(buf:StringBuf, usedGlobalList:Array<String>, ind:String)
	{
		var mults:Array<String> = [for (m in usedGlobalList) if (MULT_GLOBAL_MODS.indexOf(m) >= 0) 'm=="' + m + '"'];
		var maxs:Array<String> = [for (m in usedGlobalList) if (MAX_GLOBAL_MODS.indexOf(m) >= 0) 'm=="' + m + '"'];
		var adds:Array<String> = [for (m in usedGlobalList) if (MULT_GLOBAL_MODS.indexOf(m) < 0 && MAX_GLOBAL_MODS.indexOf(m) < 0) m];

		if (mults.length == 0 && maxs.length == 0)
		{
			buf.add(ind + 'g[m] = g[m] + v\n');
		}
		else if (adds.length == 0 && maxs.length == 0)
		{
			buf.add(ind + 'g[m] = g[m] * v\n');
		}
		else if (adds.length == 0 && mults.length == 0)
		{
			buf.add(ind + 'g[m] = math.max(g[m], v)\n');
		}
		else
		{
			var started = false;
			if (mults.length > 0)
			{
				buf.add(ind + 'if ' + mults.join(' or ') + ' then g[m]=g[m]*v');
				started = true;
			}
			if (maxs.length > 0)
			{
				buf.add((started ? ' elseif ' : ind + 'if ') + maxs.join(' or ') + ' then g[m]=math.max(g[m],v)');
				started = true;
			}
			if (adds.length > 0)
				buf.add(' else g[m]=g[m]+v');
			buf.add(' end\n');
		}
	}

	static function emitLaneAccum(buf:StringBuf, usedLaneList:Array<String>, needsTargets:Bool, ind:String)
	{
		var mults:Array<String> = [for (m in usedLaneList) if (MULT_LANE_MODS.indexOf(m) >= 0) 'm=="' + m + '"'];
		var adds:Array<String> = [for (m in usedLaneList) if (MULT_LANE_MODS.indexOf(m) < 0) m];
		var assignExpr:String = (mults.length == 0)
			? 'arr[lane][m] = arr[lane][m] + v'
			: ((adds.length == 0)
				? 'arr[lane][m] = arr[lane][m] * v'
				: ('if ' + mults.join(' or ') + ' then arr[lane][m]=arr[lane][m]*v else arr[lane][m]=arr[lane][m]+v end'));

		buf.add(ind + 'for side = 0, 1 do\n');
		buf.add(ind + '  local isP = (side == 1)\n');
		buf.add(ind + '  local arr = isP and pL or oL\n');
		buf.add(ind + '  for lane = 0, cols - 1 do\n');
		if (needsTargets)
			buf.add(ind + '    if matchesTarget(tr.target, isP, lane) then ' + assignExpr + ' end\n');
		else
			buf.add(ind + '    ' + assignExpr + '\n');
		buf.add(ind + '  end\n');
		buf.add(ind + 'end\n');
	}

	static function appendProjectData(buf:StringBuf, proj:ModchartProject)
	{
		var compactJson = ModchartData.toJson(proj, false).replace(']]', '] ]');
		buf.add(ModchartData.HYBRID_MARKER_BEGIN);
		buf.add(compactJson);
		buf.add(ModchartData.HYBRID_MARKER_END);
		buf.add('\n');
	}

	static function sanitizeComment(s:String):String
	{
		if (s == null) return '';
		return s.replace('\r', '').replace('\n', ' ');
	}

	static function escLua(s:String):String
	{
		if (s == null) return '';
		return s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n');
	}

	static function fmtNum(v:Float):String
	{
		if (Math.isNaN(v)) return '0';
		var r = Math.round(v * 10000.0) / 10000.0;
		return Std.string(r);
	}
}
