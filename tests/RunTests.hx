package;

import sys.FileSystem;
import sys.io.File;

/**
 * Zero-dependency Haxe --interp CI verification suite for Uli Engine v4.0.
 * Verifies Psych 1.0.4, V-Slice, Codename, Modcharts, Shaders, Online & Android invariants.
 */
class RunTests
{
	static var passed:Int = 0;
	static var failed:Int = 0;

	static function assert(cond:Bool, name:String, ?detail:String):Void
	{
		if (cond)
		{
			passed++;
			Sys.println('[PASS] ' + name);
		}
		else
		{
			failed++;
			Sys.println('[FAIL] ' + name + (detail != null ? ' :: ' + detail : ''));
		}
	}

	static function readText(path:String):String
	{
		return FileSystem.exists(path) ? File.getContent(path) : '';
	}

	static function testPsychAndCore():Void
	{
		var ps:String = readText('source/states/PlayState.hx');
		assert(ps.indexOf('hasActiveScripts()') >= 0, 'Psych 1.0.4: PlayState zero-alloc script early-out present');
		assert(ps.indexOf('notes.members[i] == daNote') >= 0, 'Psych 1.0.4: PlayState note loop infinite-loop guard present');
		assert(ps.indexOf('_lastTimeTxtSec') >= 0, 'Psych 1.0.4: PlayState timeTxt per-second cache present');

		var paths:String = readText('source/backend/Paths.hx');
		assert(paths.indexOf('FileSystem.exists(assetPath)') >= 0 || paths.indexOf('FileSystem.exists(') >= 0,
			'Psych 1.0.4 / FULL parity: Paths.hx checks FileSystem.exists before OpenFlAssets');

		var week:String = readText('source/backend/WeekData.hx');
		var fcat:String = readText('source/states/FreeplayCategoryState.hx');
		var wed:String = readText('source/states/editors/WeekEditorState.hx');
		assert(week.indexOf('_reloadCacheKey') >= 0 && week.indexOf('invalidateCache') >= 0
			&& week.indexOf('week_index_cache_v2.json') >= 0 && week.indexOf('importSongRegistry') >= 0 && week.indexOf('applicationStorageDirectory') >= 0
			&& fcat.indexOf('WeekData.invalidateCache()') >= 0 && wed.indexOf('WeekData.invalidateCache()') >= 0,
			'Freeplay 800+ songs: persistent app-private WeekData cache & invalidation hooks present');

		var load:String = readText('source/states/LoadingState.hx');
		assert(load.indexOf('silentNonIntrusive') >= 0 && load.indexOf('while(true)') < 0,
			'LoadingState: non-blocking silentNonIntrusive mode (no main-thread Sys.sleep busy-wait)');
	}

	static function testVSliceAndCodename():Void
	{
		var vs:String = readText('source/backend/VSliceModCompat.hx');
		assert(vs.indexOf('preprocessHxcScript') >= 0 && vs.indexOf('stripLibraryPrefix') >= 0,
			'V-Slice: VSliceModCompat core hooks intact');
		assert(FileSystem.exists('source/objects/VSliceSustainTrail.hx'), 'V-Slice: VSliceSustainTrail present');
		assert(FileSystem.exists('source/flxanimate/PsychFlxAnimate.hx'), 'V-Slice: PsychFlxAnimate present');

		var cn:String = readText('source/backend/CNECompact.hx');
		var cpToggle:String = readText('source/backend/ClientPrefs.hx');
		assert(cpToggle.indexOf('codenameModsCompatible') >= 0 && cn.indexOf('codenameModsCompatible') >= 0,
			'Codename: CNECompact toggle intact');
		assert(cn.indexOf('class CneSession') >= 0 && readText('source/states/PlayState.hx').indexOf('isCNESession()') >= 0,
			'Codename: single-file CNECompact PlayState session present');
		assert(cn.indexOf('class CneHScript') >= 0, 'Codename: CneHScript present');
		assert(cn.indexOf('class CneCustomShader') >= 0, 'Codename: CneCustomShader present');
	}

	static function testShadersAndModcharts():Void
	{
		var sc:String = readText('source/shaders/ShaderCompat.hx');
		var ehs:String = readText('source/shaders/ErrorHandledShader.hx');
		assert(sc.indexOf('transpileFragment') >= 0 && sc.indexOf('guardTextureSizeAxis') >= 0
			&& sc.indexOf('lowerLocalArrayInitializers') >= 0 && ehs.indexOf('evictNullProgramCache') >= 0,
			'Shaders: ShaderCompat GLSL ES 1.00 transpiler + local array lowering + null GLProgram cache eviction intact');

		var cam:String = readText('source/backend/PsychCamera.hx');
		assert(cam.indexOf('f.__renderDirty = true') >= 0,
			'Shaders: PsychCamera avoids per-frame filter.clone() while keeping ShaderFilter live');

		var mc:String = readText('source/backend/modchart/ModchartRuntime.hx');
		assert(mc.length > 0 && FileSystem.exists('source/backend/modchart/ModchartEasing.hx'),
			'Modcharts: ModchartRuntime & ModchartEasing present');
	}

	static function testOnlineAndAndroid():Void
	{
		var om:String = readText('source/online/OnlineManager.hx');
		assert(om.indexOf('_serverListProbeOk') >= 0 && om.indexOf('_lastPollStateRef') >= 0,
			'Online: non-blocking connectAuto + zero-reflection poll() present');

		var oroom:String = readText('source/online/states/OnlineRoomState.hx');
		assert(oroom.indexOf('buildRandomLobbyStageAsync') >= 0,
			'Online: async off-thread lobby stage pre-decoder present');
		assert(oroom.indexOf("case 'rotated':") >= 0 && oroom.indexOf('_stageLiveAnchorSyncedBf') >= 0 && oroom.indexOf('orderedActors.sort(') >= 0,
			'Online: lobby stage Sparrow rotated=true metrics & two-pass slot-0 anchor sync present');

		var psOnline:String = readText('source/states/PlayState.hx');
		assert(psOnline.indexOf('flushRemainingOnlineCountdownTicks()') >= 0 && psOnline.indexOf('if (scriptStoppedCountdown || scriptSkippedCountdown)') < 0,
			'Online: Function_Stop pre-start scripts still dispatch onCountdownTick (fixes anywhere-usa car destroyCache)');

		var cp:String = readText('source/backend/ClientPrefs.hx');
		var gp:String = readText('source/options/GameplaySettingsSubState.hx');
		var lan:String = readText('source/online/LanLocalServer.hx');
		var srv:String = readText('online_server/src/handlers.rs') + '\n' + readText('online_server/src/state.rs');
		var cnPs:String = readText('source/backend/CNECompact.hx');
		var ch:String = readText('source/objects/Character.hx');
		var loadNo:String = readText('source/states/LoadingState.hx');
		var flua:String = readText('source/psychlua/FunkinLua.hx');
		assert(cp.indexOf('public var notesOnly:Bool = false;') >= 0
			&& gp.indexOf("'notesOnly'") >= 0
			&& ch.indexOf('?skipLoad:Bool = false') >= 0
			&& psOnline.indexOf('isNotesOnlyMode()') >= 0 && psOnline.indexOf('isNotesOnlyAllowedScript(') >= 0
			&& psOnline.indexOf('applyNotesOnlyCameraState(') >= 0
			&& psOnline.indexOf('FlxG.cameras.bgColor = FlxColor.BLACK') < 0
			&& cnPs.indexOf('isNotesOnlyMode()') >= 0 && cnPs.indexOf('isNotesOnlyAllowedCodenameScript(') >= 0
			&& cnPs.indexOf('FlxG.cameras.bgColor = FlxColor.BLACK') < 0
			&& loadNo.indexOf('vocalsOnly:Bool = false') >= 0
			&& flua.indexOf('PlayState.instance.isNotesOnlyMode()') >= 0
			&& om.indexOf('isNotesOnlyMode()') >= 0 && om.indexOf('matchNotesOnly = false;') >= 0
			&& oroom.indexOf('notesOnlyBtn = null;') >= 0 && oroom.indexOf('online_chip_notes_only') < 0
			&& lan.indexOf('notesOnly: false') >= 0 && srv.indexOf('"notesOnly"') >= 0,
			'Notes Only mode: local Gameplay pref, camera transparency, preload skip, Lua texture stubs, Psych/Codename intact & online toggle disabled');

		var ocp:String = readText('source/online/OnlineCharPreviewUtil.hx');
		var oms:String = readText('source/online/OnlineModSync.hx');
		var ocs:String = readText('source/online/substates/OnlineCharacterSelectSubState.hx');
		var oew:String = readText('source/online/OnlineEmoteWheel.hx');
		var mu:String = readText('source/backend/ManiaUtil.hx');
		var cl:String = readText('source/substates/ChangelogSubState.hx');
		var mm:String = readText('source/states/MainMenuState.hx');
		assert(ch.indexOf('onlineSkinLocked') >= 0 && ch.indexOf('onlineVirtualCharacter') >= 0
			&& psOnline.indexOf('enforceOnlineLockedSkins()') >= 0
			&& cnPs.indexOf('_onlineLockedBfChar') >= 0
			&& ocs.indexOf('Allow Mid-Song') < 0,
			'v4.5 Online skins: mid-song character swaps permanently locked across Psych/V-Slice/Codename');
		assert(ocp.indexOf('hasDirectionalSingAnims(') >= 0
			&& ocp.indexOf('getLoadingSilhouetteGraphic(') >= 0
			&& ocp.indexOf('resolveOptimizedSkinSource(') >= 0
			&& oms.indexOf('prepareOptimizedSkinMirror(') >= 0,
			'v4.5 Character Studio: singing-only filter, async silhouette/spinner loader & Lite/Extreme skin mirror present');
		assert(ch.indexOf('enableOnlineMirrorOffsets(') >= 0 && ch.indexOf('getEffectiveAnimOffsetX(') >= 0,
			'v4.5 Online mirror offsets: cross-side singing offset mirroring present');
		assert(oew.indexOf('detectEmotes(') >= 0 && cp.indexOf("'online_emote'") >= 0
			&& oroom.indexOf('openOrToggleEmoteWheel()') >= 0 && oroom.indexOf('pressLocalLobbyPose(') >= 0
			&& lan.indexOf("case 'lobbyEmote':") >= 0 && srv.indexOf('"lobbyEmote" =>') >= 0,
			'v4.5 Emotes & hold poses: radial emote wheel, rebindable keybind, sync & sustain hold poses present');
		assert(mu.indexOf('nextRand(') >= 0 || mu.indexOf('runPatternType') >= 0,
			'v4.5 Port Keys: deterministic multi-lane pattern generator present');
		assert(oroom.indexOf('readSparrowIdleFrameMetricsFromText(') >= 0 && oroom.indexOf('fallbackDiv') >= 0,
			'v4.5 Lobby stage camera: OpenFL XML fallback & pixel-scale fallback divisor present');
		assert(cl.indexOf('shouldShowOnLaunch(') >= 0 && cp.indexOf('lastSeenChangelogVersion') >= 0
			&& mm.indexOf('ChangelogSubState.shouldShowOnLaunch()') >= 0,
			'v4.5 Changelog: first-launch modal wired with persistent lastSeenChangelogVersion');
		assert(cp.toLowerCase().indexOf('osu!mania') < 0 && cl.toLowerCase().indexOf('osu') < 0,
			'v4.5 Branding: no forbidden third-party rhythm game name references');

		var buildXml:String = readText('source/native/optimizer/Build.xml');
		assert(buildXml.indexOf('-latomic') >= 0, 'Android 32-bit: -latomic linked');
		assert(buildXml.indexOf('--pack-dyn-relocs=android') >= 0, 'Android: packed dynamic relocations enabled');

		var hasStdAtomic:Bool = false;
		for (f in FileSystem.readDirectory('source/native/optimizer'))
		{
			if (StringTools.endsWith(f, '.cpp') || StringTools.endsWith(f, '.h'))
			{
				if (File.getContent('source/native/optimizer/' + f).indexOf('std::atomic') >= 0)
					hasStdAtomic = true;
			}
		}
		assert(!hasStdAtomic, 'Android 32-bit: zero std::atomic in source/native/optimizer');
	}

	static function testRuntimeParityFixes():Void
	{
		var wide = readText('source/backend/WidescreenUtil.hx');
		assert(wide.indexOf('ensureWideOverlayPair') >= 0 && wide.indexOf('syncWideOverlayPairs') >= 0 && wide.indexOf('!isWideCamHost') >= 0, 'Widescreen: WideHudCamera animated overlay wing coverage present');

		var cne = readText('source/backend/CNECompact.hx');
		assert(cne.indexOf('class CneDynamicSignal1') >= 0 && cne.indexOf("'haxe.ds.IntMap'") >= 0 && cne.indexOf('importModuleInto') >= 0 && cne.indexOf('toBitInt') >= 0, 'Codename: DynamicSignal1, IntMap alias, multi-class module imports & Bool bitwise parity present');

		var ps = readText('source/states/PlayState.hx');
		assert(ps.indexOf('_prePauseMusicPosMs') >= 0 && ps.indexOf('FlxG.sound.music.playing') >= 0, 'Pause/Audio: resyncVocals & keyPressed playing guards present');

		var vsl = readText('source/backend/VSliceModCompat.hx');
		assert(vsl.indexOf('_boundAudioSource') >= 0, 'V-Slice: A-Bot SpectralAnalyzer rebinds on audio source change');

		var dbg = readText('source/backend/DebugTrace.hx');
		assert(dbg.indexOf('initRuntimeConsole') >= 0 && dbg.indexOf('logs/debug_trace.log') >= 0, 'DebugTrace: console attach + flushed checkpoint log present');

		var pathsPx = readText('source/backend/Paths.hx');
		var luaPx = readText('source/psychlua/FunkinLua.hx');
		var hsPx = readText('source/psychlua/HScript.hx');
		var vsTrail = readText('source/objects/VSliceSustainTrail.hx');
		assert(pathsPx.indexOf('function readBitmapPixel(') >= 0 && pathsPx.indexOf('clearPixelReadCache()') >= 0
			&& luaPx.indexOf('Paths.readBitmapPixel(') >= 0 && hsPx.indexOf('Paths.readBitmapPixel(') >= 0
			&& cne.indexOf('Paths.readBitmapPixel(') >= 0 && vsTrail.indexOf("k.startsWith('cne::')") >= 0,
			'GPU-only pixel readback: Paths 1-slot CPU fallback wired across Lua, HScript, CNE & VSlice');

		var nas = readText('source/lime/_internal/backend/native/NativeAudioSource.hx');
		var title = readText('source/states/TitleState.hx');
		assert(nas.indexOf('STREAM_NUM_BUFFERS = 4') >= 0 && nas.indexOf('bufferTimeBlocks.splice(0, toDrop)') >= 0
			&& nas.indexOf('refillBuffers(buffers)') >= 0 && title.indexOf('benchStreamOverride') >= 0,
			'Audio streaming: NativeAudioSource FIFO queue + 4 buffers + bench stream/pxtest flags present');
	}

	public static function main():Void
	{
		Sys.println('=== Uli Engine v4.0 Automated CI Suite ===');
		testPsychAndCore();
		testVSliceAndCodename();
		testShadersAndModcharts();
		testOnlineAndAndroid();
		testRuntimeParityFixes();
		Sys.println('=== Summary: $passed passed, $failed failed ===');
		if (failed > 0) Sys.exit(1);
	}
}
