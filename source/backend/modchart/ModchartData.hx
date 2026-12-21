package backend.modchart;

import haxe.Json;

using StringTools;

typedef ModchartKeyframe = {
	var beat:Float;
	var value:Float;
	var duration:Float;
	var ease:String;
}

typedef ModchartTrack = {
	var id:String;
	var mod:String;
	var target:String; // 'all', 'player', 'opponent', 'p:0'..'p:8', 'o:0'..'o:8'
	var muted:Bool;
	var locked:Bool;
	var color:Int;
	var keyframes:Array<ModchartKeyframe>;
}

typedef ModchartMarker = {
	var beat:Float;
	var label:String;
	var color:Int;
}

typedef ModchartProject = {
	var formatVersion:Int;
	var name:String;
	var song:String;
	var difficulty:String;
	var modDir:String;
	var mania:Int;
	var tracks:Array<ModchartTrack>;
	var markers:Array<ModchartMarker>;
}

typedef ModModifierDef = {
	var id:String;
	var name:String;
	var category:String;
	var defaultValue:Float;
	var minValue:Float;
	var maxValue:Float;
	var step:Float;
	var unit:String;
	var perLane:Bool;
	var color:Int;
	var description:String;
}

class ModchartData
{
	public static inline final FORMAT_VERSION:Int = 1;
	public static inline final HYBRID_MARKER_BEGIN:String = '--[[ULI_MODCHART_DATA_V1:';
	public static inline final HYBRID_MARKER_END:String = ':END_ULI_MODCHART_DATA]]';

	public static final CATEGORIES:Array<String> = [
		'Strums',
		'Motion',
		'3D & Scroll',
		'Camera',
		'Shaders'
	];

	public static final MOD_CATALOG:Array<ModModifierDef> = [
		// strums
		{
			id: 'strumX', name: 'Strum X', category: 'Strums',
			defaultValue: 0, minValue: -1280, maxValue: 1280, step: 10, unit: 'px',
			perLane: true, color: 0xFF4DA6FF, description: 'Horizontal offset'
		},
		{
			id: 'strumY', name: 'Strum Y', category: 'Strums',
			defaultValue: 0, minValue: -720, maxValue: 720, step: 10, unit: 'px',
			perLane: true, color: 0xFF55E08A, description: 'Vertical offset'
		},
		{
			id: 'strumZ', name: 'Strum Z', category: 'Strums',
			defaultValue: 0, minValue: -600, maxValue: 600, step: 10, unit: 'z',
			perLane: true, color: 0xFF9F7AEA, description: 'Depth offset (- closer, + farther)'
		},
		{
			id: 'strumAngle', name: 'Angle', category: 'Strums',
			defaultValue: 0, minValue: -1440, maxValue: 1440, step: 15, unit: 'deg',
			perLane: true, color: 0xFFFFB84D, description: 'Strum and note rotation'
		},
		{
			id: 'strumScaleX', name: 'Scale X', category: 'Strums',
			defaultValue: 1, minValue: -3, maxValue: 4, step: 0.05, unit: 'x',
			perLane: true, color: 0xFF38D9A9, description: 'Horizontal scale multiplier'
		},
		{
			id: 'strumScaleY', name: 'Scale Y', category: 'Strums',
			defaultValue: 1, minValue: -3, maxValue: 4, step: 0.05, unit: 'x',
			perLane: true, color: 0xFF22B8CF, description: 'Vertical scale multiplier'
		},
		{
			id: 'strumAlpha', name: 'Strum Alpha', category: 'Strums',
			defaultValue: 1, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: true, color: 0xFFA5B4FC, description: 'Receptor opacity'
		},
		{
			id: 'noteAlpha', name: 'Note Alpha', category: 'Strums',
			defaultValue: 1, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: true, color: 0xFFC4B5FD, description: 'Note opacity multiplier'
		},
		{
			id: 'flip', name: 'Flip', category: 'Strums',
			defaultValue: 0, minValue: -2, maxValue: 2, step: 0.05, unit: '',
			perLane: true, color: 0xFFF472B6, description: 'Mirrors lane order (0.5 = centered)'
		},
		{
			id: 'invert', name: 'Invert', category: 'Strums',
			defaultValue: 0, minValue: -2, maxValue: 2, step: 0.05, unit: '',
			perLane: true, color: 0xFFFB7185, description: 'Swaps adjacent pairs (L/D, U/R)'
		},
		{
			id: 'swapSides', name: 'Swap Sides', category: 'Strums',
			defaultValue: 0, minValue: -1, maxValue: 1, step: 0.05, unit: '',
			perLane: false, color: 0xFFF97316, description: 'Swaps player and opponent sides'
		},

		// motion
		{
			id: 'drunk', name: 'Drunk', category: 'Motion',
			defaultValue: 0, minValue: -6, maxValue: 6, step: 0.1, unit: '',
			perLane: true, color: 0xFFFF6B9D, description: 'Horizontal sine wave'
		},
		{
			id: 'drunkSpeed', name: 'Drunk Speed', category: 'Motion',
			defaultValue: 1, minValue: 0, maxValue: 8, step: 0.1, unit: 'x',
			perLane: false, color: 0xFFFF8CB5, description: 'Drunk wave speed multiplier'
		},
		{
			id: 'tipsy', name: 'Tipsy', category: 'Motion',
			defaultValue: 0, minValue: -6, maxValue: 6, step: 0.1, unit: '',
			perLane: true, color: 0xFF34D399, description: 'Vertical lane bounce wave'
		},
		{
			id: 'tipsySpeed', name: 'Tipsy Speed', category: 'Motion',
			defaultValue: 1, minValue: 0, maxValue: 8, step: 0.1, unit: 'x',
			perLane: false, color: 0xFF6EE7B7, description: 'Tipsy bounce speed multiplier'
		},
		{
			id: 'bumpy', name: 'Bumpy', category: 'Motion',
			defaultValue: 0, minValue: -6, maxValue: 6, step: 0.1, unit: '',
			perLane: true, color: 0xFFA78BFA, description: 'Depth ripple along notes'
		},
		{
			id: 'tornado', name: 'Tornado', category: 'Motion',
			defaultValue: 0, minValue: -4, maxValue: 4, step: 0.1, unit: '',
			perLane: true, color: 0xFF38BDF8, description: 'Horizontal weave along notes'
		},
		{
			id: 'beat', name: 'Beat', category: 'Motion',
			defaultValue: 0, minValue: -4, maxValue: 4, step: 0.1, unit: '',
			perLane: true, color: 0xFFFACC15, description: 'Horizontal punch on each beat'
		},
		{
			id: 'zigzag', name: 'ZigZag', category: 'Motion',
			defaultValue: 0, minValue: -4, maxValue: 4, step: 0.1, unit: '',
			perLane: true, color: 0xFFFB923C, description: 'Triangle wave note path'
		},
		{
			id: 'confusion', name: 'Confusion', category: 'Motion',
			defaultValue: 0, minValue: -8, maxValue: 8, step: 0.1, unit: '',
			perLane: true, color: 0xFFE879F9, description: 'Continuous note spin'
		},
		{
			id: 'dizzy', name: 'Dizzy', category: 'Motion',
			defaultValue: 0, minValue: -6, maxValue: 6, step: 0.1, unit: '',
			perLane: true, color: 0xFFC084FC, description: 'Notes twist near receptors'
		},
		{
			id: 'orbit', name: 'Orbit', category: 'Motion',
			defaultValue: 0, minValue: -4, maxValue: 4, step: 0.1, unit: '',
			perLane: true, color: 0xFF60A5FA, description: 'Circular motion per lane'
		},
		{
			id: 'hidden', name: 'Hidden', category: 'Motion',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: true, color: 0xFF94A3B8, description: 'Fade notes out near receptors'
		},
		{
			id: 'sudden', name: 'Sudden', category: 'Motion',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: true, color: 0xFFCBD5E1, description: 'Fade notes in near receptors'
		},
		{
			id: 'blink', name: 'Blink', category: 'Motion',
			defaultValue: 0, minValue: 0, maxValue: 4, step: 0.1, unit: '',
			perLane: true, color: 0xFFFDE047, description: 'Note opacity pulse'
		},

		// 3D & scroll
		{
			id: 'reverse', name: 'Reverse', category: '3D & Scroll',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: true, color: 0xFF2DD4BF, description: 'Blend upscroll and downscroll'
		},
		{
			id: 'centered', name: 'Centered', category: '3D & Scroll',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: true, color: 0xFF5EEAD4, description: 'Move receptors to screen center'
		},
		{
			id: 'direction', name: 'Direction', category: '3D & Scroll',
			defaultValue: 0, minValue: -360, maxValue: 360, step: 5, unit: 'deg',
			perLane: true, color: 0xFF818CF8, description: 'Note scroll angle offset'
		},
		{
			id: 'scrollSpeed', name: 'Scroll Speed', category: '3D & Scroll',
			defaultValue: 1, minValue: -3, maxValue: 4, step: 0.05, unit: 'x',
			perLane: true, color: 0xFF34D399, description: 'Scroll speed multiplier'
		},
		{
			id: 'boost', name: 'Boost', category: '3D & Scroll',
			defaultValue: 0, minValue: -3, maxValue: 3, step: 0.1, unit: '',
			perLane: true, color: 0xFFF59E0B, description: 'Accelerate notes into receptors'
		},
		{
			id: 'brake', name: 'Brake', category: '3D & Scroll',
			defaultValue: 0, minValue: -3, maxValue: 3, step: 0.1, unit: '',
			perLane: true, color: 0xFFEF4444, description: 'Decelerate notes into receptors'
		},
		{
			id: 'wave', name: 'Wave', category: '3D & Scroll',
			defaultValue: 0, minValue: -3, maxValue: 3, step: 0.1, unit: '',
			perLane: true, color: 0xFF06B6D4, description: 'Pulsing scroll speed wave'
		},
		{
			id: 'boomerang', name: 'Boomerang', category: '3D & Scroll',
			defaultValue: 0, minValue: -2, maxValue: 2, step: 0.1, unit: '',
			perLane: true, color: 0xFFEC4899, description: 'Notes arc past and return'
		},
		{
			id: 'rotateX', name: 'Rotate X', category: '3D & Scroll',
			defaultValue: 0, minValue: -180, maxValue: 180, step: 5, unit: 'deg',
			perLane: false, color: 0xFFA855F7, description: '3D pitch tilt'
		},
		{
			id: 'rotateY', name: 'Rotate Y', category: '3D & Scroll',
			defaultValue: 0, minValue: -180, maxValue: 180, step: 5, unit: 'deg',
			perLane: false, color: 0xFF8B5CF6, description: '3D yaw turn'
		},
		{
			id: 'rotateZ', name: 'Rotate Z', category: '3D & Scroll',
			defaultValue: 0, minValue: -360, maxValue: 360, step: 5, unit: 'deg',
			perLane: false, color: 0xFF6366F1, description: 'Playfield roll angle'
		},

		// camera
		{
			id: 'camHudX', name: 'HUD X', category: 'Camera',
			defaultValue: 0, minValue: -1280, maxValue: 1280, step: 10, unit: 'px',
			perLane: false, color: 0xFF3B82F6, description: 'HUD camera X offset'
		},
		{
			id: 'camHudY', name: 'HUD Y', category: 'Camera',
			defaultValue: 0, minValue: -720, maxValue: 720, step: 10, unit: 'px',
			perLane: false, color: 0xFF2563EB, description: 'HUD camera Y offset'
		},
		{
			id: 'camHudAngle', name: 'HUD Angle', category: 'Camera',
			defaultValue: 0, minValue: -360, maxValue: 360, step: 2, unit: 'deg',
			perLane: false, color: 0xFF60A5FA, description: 'HUD camera tilt'
		},
		{
			id: 'camHudZoom', name: 'HUD Zoom', category: 'Camera',
			defaultValue: 0, minValue: -0.7, maxValue: 2.0, step: 0.02, unit: '+',
			perLane: false, color: 0xFF93C5FD, description: 'Additive HUD zoom'
		},
		{
			id: 'camHudAlpha', name: 'HUD Alpha', category: 'Camera',
			defaultValue: 1, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: false, color: 0xFFBFDBFE, description: 'HUD camera opacity'
		},
		{
			id: 'camGameAngle', name: 'Game Angle', category: 'Camera',
			defaultValue: 0, minValue: -360, maxValue: 360, step: 2, unit: 'deg',
			perLane: false, color: 0xFF10B981, description: 'Stage camera tilt'
		},
		{
			id: 'camGameZoom', name: 'Game Zoom', category: 'Camera',
			defaultValue: 0, minValue: -0.6, maxValue: 2.0, step: 0.02, unit: '+',
			perLane: false, color: 0xFF34D399, description: 'Additive stage zoom'
		},
		{
			id: 'camShake', name: 'Shake', category: 'Camera',
			defaultValue: 0, minValue: 0, maxValue: 0.1, step: 0.002, unit: '',
			perLane: false, color: 0xFFEF4444, description: 'Camera shake intensity'
		},
		{
			id: 'camFlash', name: 'Flash', category: 'Camera',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: false, color: 0xFFFFFFFF, description: 'White screen flash opacity'
		},
		{
			id: 'cinematicBars', name: 'Letterbox', category: 'Camera',
			defaultValue: 0, minValue: 0, maxValue: 200, step: 5, unit: 'px',
			perLane: false, color: 0xFF64748B, description: 'Top and bottom black bar height'
		},
		{
			id: 'stageDim', name: 'Stage Dim', category: 'Camera',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: false, color: 0xFF475569, description: 'Darken stage behind notes'
		},

		// shaders
		{
			id: 'fxChromatic', name: 'Chromatic', category: 'Shaders',
			defaultValue: 0, minValue: -0.05, maxValue: 0.05, step: 0.002, unit: '',
			perLane: false, color: 0xFFFF4D6D, description: 'RGB channel split'
		},
		{
			id: 'fxGlitch', name: 'Glitch', category: 'Shaders',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: false, color: 0xFFE11D48, description: 'Horizontal slice glitch'
		},
		{
			id: 'fxBarrel', name: 'Barrel', category: 'Shaders',
			defaultValue: 0, minValue: -1.5, maxValue: 1.5, step: 0.05, unit: '',
			perLane: false, color: 0xFFD946EF, description: 'Lens warp (+ barrel, - pincushion)'
		},
		{
			id: 'fxWave', name: 'Screen Wave', category: 'Shaders',
			defaultValue: 0, minValue: 0, maxValue: 0.15, step: 0.005, unit: '',
			perLane: false, color: 0xFF0EA5E9, description: 'Ripple screen distortion'
		},
		{
			id: 'fxPixelate', name: 'Pixelate', category: 'Shaders',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: false, color: 0xFF14B8A6, description: 'Mosaic pixelation'
		},
		{
			id: 'fxVignette', name: 'Vignette', category: 'Shaders',
			defaultValue: 0, minValue: 0, maxValue: 1.5, step: 0.05, unit: '',
			perLane: false, color: 0xFF6366F1, description: 'Darkened edge vignette'
		},
		{
			id: 'fxHue', name: 'Hue Shift', category: 'Shaders',
			defaultValue: 0, minValue: -180, maxValue: 180, step: 5, unit: 'deg',
			perLane: false, color: 0xFFF59E0B, description: 'Color hue rotation'
		},
		{
			id: 'fxSaturation', name: 'Saturation', category: 'Shaders',
			defaultValue: 1, minValue: 0, maxValue: 3, step: 0.05, unit: 'x',
			perLane: false, color: 0xFF84CC16, description: 'Color saturation multiplier'
		},
		{
			id: 'fxInvert', name: 'Invert', category: 'Shaders',
			defaultValue: 0, minValue: 0, maxValue: 1, step: 0.05, unit: '',
			perLane: false, color: 0xFFE2E8F0, description: 'Invert screen colors'
		}
	];

	static var _defMap:Map<String, ModModifierDef> = null;
	static var _nextIdCounter:Int = 1;

	public static function getDef(modId:String):ModModifierDef
	{
		if (_defMap == null)
		{
			_defMap = new Map();
			for (d in MOD_CATALOG)
				_defMap.set(d.id, d);
		}
		return _defMap.get(modId);
	}

	public static function getDefaultValue(modId:String):Float
	{
		var d = getDef(modId);
		return d != null ? d.defaultValue : 0.0;
	}

	public static function getByCategory(category:String):Array<ModModifierDef>
	{
		var out:Array<ModModifierDef> = [];
		for (d in MOD_CATALOG)
		{
			if (d.category == category)
				out.push(d);
		}
		return out;
	}

	public static function makeTrackId(modId:String):String
	{
		return modId + '_' + (_nextIdCounter++);
	}

	public static function createEmpty(song:String = 'bopeebo', difficulty:String = 'hard', modDir:String = '', mania:Int = 3):ModchartProject
	{
		return {
			formatVersion: FORMAT_VERSION,
			name: (song != null && song.length > 0) ? (song + ' Modchart') : 'Untitled Modchart',
			song: song != null ? song : 'bopeebo',
			difficulty: difficulty != null ? difficulty : 'hard',
			modDir: modDir != null ? modDir : '',
			mania: mania,
			tracks: [],
			markers: []
		};
	}

	public static function createTrack(modId:String, target:String = 'all'):ModchartTrack
	{
		var def = getDef(modId);
		var col:Int = def != null ? def.color : 0xFF4DA6FF;
		var actualTarget:String = (def != null && !def.perLane) ? 'all' : (target != null && target.length > 0 ? target : 'all');
		return {
			id: makeTrackId(modId),
			mod: modId,
			target: actualTarget,
			muted: false,
			locked: false,
			color: col,
			keyframes: []
		};
	}

	public static function findOrCreateTrack(proj:ModchartProject, modId:String, target:String = 'all'):ModchartTrack
	{
		if (proj == null) return null;
		var def = getDef(modId);
		var actualTarget:String = (def != null && !def.perLane) ? 'all' : (target != null && target.length > 0 ? target : 'all');
		for (tr in proj.tracks)
		{
			if (tr != null && tr.mod == modId && tr.target == actualTarget)
				return tr;
		}
		var created = createTrack(modId, actualTarget);
		proj.tracks.push(created);
		return created;
	}

	public static function sortKeyframes(tr:ModchartTrack)
	{
		if (tr == null || tr.keyframes == null) return;
		tr.keyframes.sort(function(a, b) {
			if (a.beat < b.beat) return -1;
			if (a.beat > b.beat) return 1;
			return 0;
		});
	}

	public static function upsertKeyframe(tr:ModchartTrack, beat:Float, value:Float, duration:Float = 0.0, ease:String = 'quadOut', snapTolerance:Float = 0.01):ModchartKeyframe
	{
		if (tr == null) return null;
		var cleanBeat = Math.max(0.0, Math.round(beat * 1000.0) / 1000.0);
		var cleanDur = Math.max(0.0, Math.round(duration * 1000.0) / 1000.0);
		for (kf in tr.keyframes)
		{
			if (Math.abs(kf.beat - cleanBeat) <= snapTolerance)
			{
				kf.beat = cleanBeat;
				kf.value = value;
				kf.duration = cleanDur;
				kf.ease = ease;
				sortKeyframes(tr);
				return kf;
			}
		}
		var created:ModchartKeyframe = {
			beat: cleanBeat,
			value: value,
			duration: cleanDur,
			ease: ease != null && ease.length > 0 ? ease : 'quadOut'
		};
		tr.keyframes.push(created);
		sortKeyframes(tr);
		return created;
	}

	public static function targetLabel(target:String):String
	{
		if (target == null || target == '' || target == 'all') return 'All';
		if (target == 'player') return 'Player';
		if (target == 'opponent') return 'Opponent';
		if (target.startsWith('p:')) return 'BF L' + (Std.parseInt(target.substr(2)) + 1);
		if (target.startsWith('o:')) return 'Opp L' + (Std.parseInt(target.substr(2)) + 1);
		return target;
	}

	public static function targetMatchesLane(target:String, isPlayer:Bool, lane:Int):Bool
	{
		if (target == null || target == '' || target == 'all') return true;
		if (target == 'player') return isPlayer;
		if (target == 'opponent') return !isPlayer;
		if (target.startsWith('p:')) return isPlayer && Std.parseInt(target.substr(2)) == lane;
		if (target.startsWith('o:')) return !isPlayer && Std.parseInt(target.substr(2)) == lane;
		return false;
	}

	public static function toJson(proj:ModchartProject, pretty:Bool = true):String
	{
		if (proj == null) return '{}';
		return pretty ? Json.stringify(proj, null, '  ') : Json.stringify(proj);
	}

	public static function fromJson(raw:String):ModchartProject
	{
		if (raw == null || raw.trim().length == 0) return null;
		try
		{
			var dyn:Dynamic = Json.parse(raw);
			if (dyn == null) return null;
			// do not hijack external modcharting tools modchart.json files (modifiers/events without tracks)
			if (dyn.tracks == null && dyn.formatVersion == null) return null;
			var proj:ModchartProject = {
				formatVersion: dyn.formatVersion != null ? Std.int(dyn.formatVersion) : FORMAT_VERSION,
				name: dyn.name != null ? Std.string(dyn.name) : 'Untitled Modchart',
				song: dyn.song != null ? Std.string(dyn.song) : '',
				difficulty: dyn.difficulty != null ? Std.string(dyn.difficulty) : 'hard',
				modDir: dyn.modDir != null ? Std.string(dyn.modDir) : '',
				mania: dyn.mania != null ? Std.int(dyn.mania) : 3,
				tracks: [],
				markers: []
			};

			if (dyn.tracks != null && Std.isOfType(dyn.tracks, Array))
			{
				var arr:Array<Dynamic> = cast dyn.tracks;
				for (td in arr)
				{
					if (td == null || td.mod == null) continue;
					var modId = Std.string(td.mod);
					var def = getDef(modId);
					var tr:ModchartTrack = {
						id: td.id != null ? Std.string(td.id) : makeTrackId(modId),
						mod: modId,
						target: td.target != null ? Std.string(td.target) : 'all',
						muted: td.muted == true,
						locked: td.locked == true,
						color: td.color != null ? Std.int(td.color) : (def != null ? def.color : 0xFF4DA6FF),
						keyframes: []
					};
					if (td.keyframes != null && Std.isOfType(td.keyframes, Array))
					{
						var kArr:Array<Dynamic> = cast td.keyframes;
						for (kd in kArr)
						{
							if (kd == null) continue;
							tr.keyframes.push({
								beat: kd.beat != null ? Std.parseFloat(Std.string(kd.beat)) : 0.0,
								value: kd.value != null ? Std.parseFloat(Std.string(kd.value)) : getDefaultValue(modId),
								duration: kd.duration != null ? Std.parseFloat(Std.string(kd.duration)) : 0.0,
								ease: kd.ease != null ? Std.string(kd.ease) : 'quadOut'
							});
						}
						sortKeyframes(tr);
					}
					proj.tracks.push(tr);
				}
			}

			if (dyn.markers != null && Std.isOfType(dyn.markers, Array))
			{
				var mArr:Array<Dynamic> = cast dyn.markers;
				for (md in mArr)
				{
					if (md == null) continue;
					proj.markers.push({
						beat: md.beat != null ? Std.parseFloat(Std.string(md.beat)) : 0.0,
						label: md.label != null ? Std.string(md.label) : 'Marker',
						color: md.color != null ? Std.int(md.color) : 0xFFFACC15
					});
				}
			}
			return proj;
		}
		catch (e:Dynamic)
		{
			trace('[ModchartData] Failed to parse project JSON: ' + e);
			return null;
		}
	}

	public static function extractFromHybridLua(luaText:String):ModchartProject
	{
		if (luaText == null || luaText.length == 0) return null;
		var startIdx:Int = luaText.indexOf(HYBRID_MARKER_BEGIN);
		if (startIdx < 0) return null;
		startIdx += HYBRID_MARKER_BEGIN.length;
		var endIdx:Int = luaText.indexOf(HYBRID_MARKER_END, startIdx);
		if (endIdx < 0) return null;
		var payload = luaText.substring(startIdx, endIdx).trim();
		return fromJson(payload);
	}

	public static function isHybridModchartLua(luaText:String):Bool
	{
		return luaText != null && luaText.indexOf(HYBRID_MARKER_BEGIN) >= 0;
	}

	public static function cloneProject(proj:ModchartProject):ModchartProject
	{
		return fromJson(toJson(proj, false));
	}

	// presets

	public static function applyPresetMacro(proj:ModchartProject, presetId:String, startBeat:Float, lengthBeats:Float = 16.0, intensity:Float = 1.0, target:String = 'all')
	{
		if (proj == null) return;
		var s = Math.max(0.0, startBeat);
		var len = Math.max(2.0, lengthBeats);
		var endB:Float = s + len;

		switch (presetId)
		{
			case 'fullSongShowcase':
				// full multi-phase crazy showcase (0..64 beats) designed to look awesome & stay playable
				applyPresetMacro(proj, 'beatBounce', s, 16.0, 0.85 * intensity, target);
				applyPresetMacro(proj, 'drunkWave', s + 16.0, 16.0, 1.0 * intensity, target);
				applyPresetMacro(proj, 'chaosDrop', s + 32.0, 16.0, 1.0 * intensity, target);
				applyPresetMacro(proj, 'reverseWave', s + 48.0, 16.0, 1.0 * intensity, 'player');
				applyPresetMacro(proj, 'tornadoChaos', s + 64.0, 16.0, 0.9 * intensity, target);
				applyPresetMacro(proj, 'orbit3D', s + 80.0, 16.0, 0.85 * intensity, target);

			case 'beatBounce':
				var trY = findOrCreateTrack(proj, 'strumY', target);
				var trZoom = findOrCreateTrack(proj, 'camHudZoom', 'all');
				var trAng = findOrCreateTrack(proj, 'camHudAngle', 'all');
				var b:Float = s;
				var flipSign = 1.0;
				while (b < endB)
				{
					upsertKeyframe(trY, b, 32 * intensity, 0, 'instant');
					upsertKeyframe(trY, b + 0.75, 0, 0.75, 'expoOut');
					upsertKeyframe(trZoom, b, 0.06 * intensity, 0, 'instant');
					upsertKeyframe(trZoom, b + 0.75, 0, 0.75, 'quadOut');
					upsertKeyframe(trAng, b, 4.5 * intensity * flipSign, 0, 'instant');
					upsertKeyframe(trAng, b + 0.85, 0, 0.85, 'cubeOut');
					flipSign = -flipSign;
					b += 1.0;
				}

			case 'drunkWave':
				var trD = findOrCreateTrack(proj, 'drunk', target);
				var trT = findOrCreateTrack(proj, 'tipsy', target);
				var trB = findOrCreateTrack(proj, 'bumpy', target);
				upsertKeyframe(trD, s, 0, 0, 'instant');
				upsertKeyframe(trD, s + 1.0, 1.4 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trD, endB, 0, 1.0, 'sineInOut');
				upsertKeyframe(trT, s, 0, 0, 'instant');
				upsertKeyframe(trT, s + 1.0, 1.1 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trT, endB, 0, 1.0, 'sineInOut');
				upsertKeyframe(trB, s, 0, 0, 'instant');
				upsertKeyframe(trB, s + 1.0, 0.8 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trB, endB, 0, 1.0, 'sineInOut');

			case 'chaosDrop':
				var trDrunk = findOrCreateTrack(proj, 'drunk', target);
				var trBeat = findOrCreateTrack(proj, 'beat', target);
				var trRotY = findOrCreateTrack(proj, 'rotateY', 'all');
				var trChr = findOrCreateTrack(proj, 'fxChromatic', 'all');
				var trGlitch = findOrCreateTrack(proj, 'fxGlitch', 'all');
				var trBarrel = findOrCreateTrack(proj, 'fxBarrel', 'all');
				var trShake = findOrCreateTrack(proj, 'camShake', 'all');
				var trFlash = findOrCreateTrack(proj, 'camFlash', 'all');
				var trBars = findOrCreateTrack(proj, 'cinematicBars', 'all');

				// impact RIGHT ON beat s
				upsertKeyframe(trFlash, s, 0.85, 0, 'instant');
				upsertKeyframe(trFlash, s + 1.2, 0, 1.2, 'expoOut');
				upsertKeyframe(trShake, s, 0.022 * intensity, 0, 'instant');
				upsertKeyframe(trShake, s + 1.4, 0, 1.4, 'quadOut');
				upsertKeyframe(trBars, s, 0, 0, 'instant');
				upsertKeyframe(trBars, s + 0.5, 68 * intensity, 0.5, 'expoOut');
				upsertKeyframe(trDrunk, s, 0, 0, 'instant');
				upsertKeyframe(trDrunk, s + 0.5, 1.6 * intensity, 0.5, 'backOut');
				upsertKeyframe(trBeat, s, 1.8 * intensity, 0, 'instant');
				upsertKeyframe(trBarrel, s, 0, 0, 'instant');
				upsertKeyframe(trBarrel, s + 0.5, 0.45 * intensity, 0.5, 'backOut');
				upsertKeyframe(trChr, s, 0.016 * intensity, 0, 'instant');
				upsertKeyframe(trChr, s + 1.0, 0.005 * intensity, 1.0, 'quadOut');
				upsertKeyframe(trGlitch, s, 0.45 * intensity, 0, 'instant');
				upsertKeyframe(trGlitch, s + 0.9, 0, 0.9, 'expoOut');
				upsertKeyframe(trRotY, s, 0, 0, 'instant');

				var b = s + 2.0;
				var dir = 1.0;
				while (b < endB)
				{
					upsertKeyframe(trRotY, b, 24 * intensity * dir, 1.8, 'sineInOut');
					if (Std.int(b - s) % 4 == 0)
					{
						upsertKeyframe(trGlitch, b, 0.35 * intensity, 0, 'instant');
						upsertKeyframe(trGlitch, b + 0.5, 0, 0.5, 'expoOut');
						upsertKeyframe(trChr, b, 0.014 * intensity, 0, 'instant');
						upsertKeyframe(trChr, b + 0.6, 0.004 * intensity, 0.6, 'quadOut');
					}
					dir = -dir;
					b += 2.0;
				}

				// clean recovery arriving at endB
				upsertKeyframe(trDrunk, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trBeat, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trRotY, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trBarrel, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trChr, endB, 0, 1.0, 'quadOut');
				upsertKeyframe(trBars, endB, 0, 1.0, 'expoOut');

			case 'strumSwap':
				var trSwap = findOrCreateTrack(proj, 'swapSides', 'all');
				var trFlip = findOrCreateTrack(proj, 'flip', target);
				var d = Math.min(2.0, len * 0.25);
				upsertKeyframe(trSwap, s, 0.0, 0, 'instant');
				upsertKeyframe(trSwap, s + d, 1.0, d, 'backInOut');
				upsertKeyframe(trFlip, s + d, 0.0, 0, 'instant');
				upsertKeyframe(trFlip, s + d * 2.0, 1.0, d, 'expoInOut');
				upsertKeyframe(trFlip, endB - d, 0.0, d, 'expoInOut');
				upsertKeyframe(trSwap, endB, 0.0, d, 'backInOut');

			case 'reverseWave':
				var cols:Int = proj.mania + 1;
				var prefix = (target == 'opponent') ? 'o:' : 'p:';
				for (lane in 0...cols)
				{
					var trRev = findOrCreateTrack(proj, 'reverse', prefix + lane);
					var off = lane * 0.5;
					upsertKeyframe(trRev, s + off, 0.0, 0, 'instant');
					upsertKeyframe(trRev, s + off + 1.25, 1.0, 1.25, 'expoInOut');
					upsertKeyframe(trRev, endB - (cols - 1 - lane) * 0.25, 0.0, 1.25, 'expoInOut');
				}

			case 'orbit3D':
				var trOrb = findOrCreateTrack(proj, 'orbit', target);
				var trRX = findOrCreateTrack(proj, 'rotateX', 'all');
				var trRZ = findOrCreateTrack(proj, 'rotateZ', 'all');
				var trZ = findOrCreateTrack(proj, 'strumZ', target);
				upsertKeyframe(trOrb, s, 0, 0, 'instant');
				upsertKeyframe(trOrb, s + 1.5, 1.2 * intensity, 1.5, 'sineInOut');
				upsertKeyframe(trOrb, endB, 0, 1.5, 'expoOut');
				upsertKeyframe(trRX, s, 0, 0, 'instant');
				upsertKeyframe(trRX, s + 1.5, 28 * intensity, 1.5, 'sineInOut');
				upsertKeyframe(trRX, endB, 0, 1.5, 'expoOut');
				upsertKeyframe(trRZ, s, 0, 0, 'instant');
				upsertKeyframe(trRZ, endB - 0.05, 360 * intensity, len - 0.05, 'sineInOut');
				upsertKeyframe(trRZ, endB, 0, 0, 'instant');
				upsertKeyframe(trZ, s, 0, 0, 'instant');
				upsertKeyframe(trZ, s + len * 0.5, 90 * intensity, len * 0.5, 'sineInOut');
				upsertKeyframe(trZ, endB, 0, len * 0.5, 'sineInOut');

			case 'spin360':
				var trA = findOrCreateTrack(proj, 'strumAngle', target);
				var trHudA = findOrCreateTrack(proj, 'camHudAngle', 'all');
				var trDir = findOrCreateTrack(proj, 'direction', target);
				var d = Math.min(2.0, len * 0.5);
				upsertKeyframe(trA, s, 0, 0, 'instant');
				upsertKeyframe(trA, s + d, 360 * intensity, d, 'backInOut');
				upsertKeyframe(trA, s + d + 0.05, 0, 0, 'instant');
				upsertKeyframe(trHudA, s, 0, 0, 'instant');
				upsertKeyframe(trHudA, s + len * 0.25, 18 * intensity, len * 0.25, 'expoOut');
				upsertKeyframe(trHudA, s + len * 0.75, -18 * intensity, len * 0.5, 'sineInOut');
				upsertKeyframe(trHudA, endB, 0, len * 0.25, 'expoOut');
				upsertKeyframe(trDir, s, 0, 0, 'instant');
				upsertKeyframe(trDir, s + 1.0, 25 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trDir, s + len * 0.5 + 1.0, -25 * intensity, 1.5, 'sineInOut');
				upsertKeyframe(trDir, endB, 0, 1.0, 'expoOut');

			case 'tornadoChaos':
				var trTor = findOrCreateTrack(proj, 'tornado', target);
				var trZig = findOrCreateTrack(proj, 'zigzag', target);
				var trWave = findOrCreateTrack(proj, 'wave', target);
				var trConf = findOrCreateTrack(proj, 'confusion', target);
				upsertKeyframe(trTor, s, 0, 0, 'instant');
				upsertKeyframe(trTor, s + 1.0, 1.3 * intensity, 1.0, 'expoOut');
				upsertKeyframe(trTor, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trZig, s + len * 0.2, 0, 0, 'instant');
				upsertKeyframe(trZig, s + len * 0.2 + 1.0, 0.9 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trZig, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trWave, s, 0, 0, 'instant');
				upsertKeyframe(trWave, s + 1.0, 0.8 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trWave, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trConf, s, 0, 0, 'instant');
				upsertKeyframe(trConf, s + 1.0, 1.5 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trConf, endB, 0, 1.0, 'expoOut');

			case 'glitchCinematic':
				var trDim = findOrCreateTrack(proj, 'stageDim', 'all');
				var trBars = findOrCreateTrack(proj, 'cinematicBars', 'all');
				var trVig = findOrCreateTrack(proj, 'fxVignette', 'all');
				var trWave = findOrCreateTrack(proj, 'fxWave', 'all');
				var trHue = findOrCreateTrack(proj, 'fxHue', 'all');
				upsertKeyframe(trDim, s, 0, 0, 'instant');
				upsertKeyframe(trDim, s + 1.0, 0.65 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trDim, endB, 0, 1.0, 'sineInOut');
				upsertKeyframe(trBars, s, 0, 0, 'instant');
				upsertKeyframe(trBars, s + 1.0, 80 * intensity, 1.0, 'expoOut');
				upsertKeyframe(trBars, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trVig, s, 0, 0, 'instant');
				upsertKeyframe(trVig, s + 1.0, 0.8 * intensity, 1.0, 'sineInOut');
				upsertKeyframe(trVig, endB, 0, 1.0, 'sineInOut');
				upsertKeyframe(trWave, s, 0, 0, 'instant');
				upsertKeyframe(trWave, s + 1.5, 0.03 * intensity, 1.5, 'sineInOut');
				upsertKeyframe(trWave, endB, 0, 1.0, 'expoOut');
				upsertKeyframe(trHue, s, 0, 0, 'instant');
				upsertKeyframe(trHue, s + len * 0.5, 180 * intensity, len * 0.5, 'sineInOut');
				upsertKeyframe(trHue, endB, 0, len * 0.5, 'sineInOut');
		}
	}
}
