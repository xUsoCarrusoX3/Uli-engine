package backend;

import flixel.sound.FlxSound;
#if (lime_cffi && lime_openal)
import lime.media.openal.AL;
import lime.media.openal.ALAuxiliaryEffectSlot;
import lime.media.openal.ALEffect;
import lime.media.openal.ALFilter;
import lime.media.openal.ALSource;
#end

// keeps pitch via OpenAL EFX when playback rate != 1
@:access(flixel.sound.FlxSound)
@:access(openfl.media.SoundChannel)
@:access(lime.media.AudioSource)
@:access(lime._internal.backend.native.NativeAudioSource)
class KeepPitchUtil
{
	#if (lime_cffi && lime_openal)
	static var _inited:Bool = false;
	static var _supported:Bool = false;
	static var _initAttempts:Int = 0;
	static var _nextRetryAt:Float = 0.0;
	static var _aux:ALAuxiliaryEffectSlot = null;
	static var _effect:ALEffect = null;
	static var _dryMuteFilter:ALFilter = null;
	static var _lastCoarse:Int = 999;
	static var _lastFine:Int = 999;
	static var _boundSources:Array<ALSource> = [];

	static function ensureInit():Bool
	{
		if (_supported) return true;
		if (_inited && (_initAttempts >= 6 || haxe.Timer.stamp() < _nextRetryAt))
			return false;
		_inited = true;
		_initAttempts++;
		_nextRetryAt = haxe.Timer.stamp() + 0.5;
		_supported = false;
		_lastCoarse = 999;
		_lastFine = 999;
		try
		{
			while (AL.getError() != AL.NO_ERROR) {}
			if (_effect == null)
				_effect = AL.createEffect();
			var err = AL.getError();
			if (_effect == null || err != AL.NO_ERROR)
			{
				backend.DebugTrace.code('KP:ERR', 'createEffect err=' + err + ' eff=' + Std.string(_effect) + ' try=' + _initAttempts);
				_effect = null;
				return false;
			}

			AL.effecti(_effect, AL.EFFECT_TYPE, AL.EFFECT_PITCH_SHIFTER);
			err = AL.getError();
			if (err != AL.NO_ERROR)
			{
				backend.DebugTrace.code('KP:ERR', 'EFFECT_PITCH_SHIFTER err=' + err + ' isEff=' + AL.isEffect(_effect));
				return false;
			}

			if (_aux == null)
				_aux = AL.createAux();
			err = AL.getError();
			if (_aux == null || err != AL.NO_ERROR)
			{
				backend.DebugTrace.code('KP:ERR', 'createAux err=' + err + ' aux=' + Std.string(_aux) + ' try=' + _initAttempts);
				_aux = null;
				return false;
			}

			AL.auxi(_aux, AL.EFFECTSLOT_EFFECT, _effect);
			AL.auxf(_aux, AL.EFFECTSLOT_GAIN, 1.0);
			err = AL.getError();
			if (err != AL.NO_ERROR)
			{
				backend.DebugTrace.code('KP:ERR', 'auxi/auxf err=' + err + ' isAux=' + AL.isAux(_aux));
				return false;
			}

			if (_dryMuteFilter == null)
				_dryMuteFilter = AL.createFilter();
			err = AL.getError();
			if (_dryMuteFilter == null || err != AL.NO_ERROR)
			{
				backend.DebugTrace.code('KP:ERR', 'createFilter err=' + err + ' flt=' + Std.string(_dryMuteFilter) + ' try=' + _initAttempts);
				_dryMuteFilter = null;
				return false;
			}

			// OpenAL Soft may report isFilter=false before FILTER_TYPE is assigned, so configure first then check AL error.
			AL.filteri(_dryMuteFilter, AL.FILTER_TYPE, AL.FILTER_LOWPASS);
			AL.filterf(_dryMuteFilter, AL.LOWPASS_GAIN, 0.0);
			AL.filterf(_dryMuteFilter, AL.LOWPASS_GAINHF, 0.0);
			err = AL.getError();
			if (err != AL.NO_ERROR)
			{
				backend.DebugTrace.code('KP:ERR', 'lowpass err=' + err + ' isFlt=' + AL.isFilter(_dryMuteFilter) + ' try=' + _initAttempts);
				return false;
			}

			backend.DebugTrace.code('KP:INIT_OK', 'OpenAL EFX pitch shifter ready (try=' + _initAttempts + ')');
			_supported = true;
		}
		catch (e:Dynamic)
		{
			backend.DebugTrace.code('KP:EXC', Std.string(e));
			_supported = false;
		}
		return _supported;
	}

	static inline function getHandle(snd:FlxSound):ALSource
	{
		if (snd == null || snd._channel == null) return null;
		var src = snd._channel.__audioSource;
		if (src == null || src.__backend == null) return null;
		return src.__backend.handle;
	}

	static function unbindHandle(handle:ALSource)
	{
		if (handle == null) return;
		try
		{
			if (AL.isSource(handle))
			{
				AL.removeDirectFilter(handle);
				AL.removeSend(handle, 0);
			}
		}
		catch (_:Dynamic) {}
	}
	#end

	public static function sync(sounds:Array<FlxSound>, rate:Float, enabled:Bool)
	{
		#if (lime_cffi && lime_openal)
		var wantShift = enabled && Math.abs(rate - 1.0) > 0.005;
		if (!wantShift)
		{
			if (_boundSources.length > 0)
				clear();
			return;
		}

		if (!ensureInit() || sounds == null || sounds.length == 0)
			return;

		// openal pitch shifter range: [-12, 12] coarse, [-50, 50] fine
		var semitones = -12.0 * (Math.log(rate) / Math.log(2.0));
		if (semitones < -12.5) semitones = -12.5;
		if (semitones > 12.5) semitones = 12.5;

		var coarse = Math.round(semitones);
		if (coarse < -12) coarse = -12;
		if (coarse > 12) coarse = 12;

		var fine = Math.round((semitones - coarse) * 100.0);
		if (fine < -50) fine = -50;
		if (fine > 50) fine = 50;

		if (coarse != _lastCoarse || fine != _lastFine)
		{
			_lastCoarse = coarse;
			_lastFine = fine;
			try
			{
				AL.effecti(_effect, AL.PITCH_SHIFTER_COARSE_TUNE, coarse);
				AL.effecti(_effect, AL.PITCH_SHIFTER_FINE_TUNE, fine);
				AL.auxi(_aux, AL.EFFECTSLOT_EFFECT, _effect);
			}
			catch (_:Dynamic) {}
		}

		var currentHandles:Array<ALSource> = [];
		for (snd in sounds)
		{
			var h:ALSource = getHandle(snd);
			if (h != null && !currentHandles.contains(h))
				currentHandles.push(h);
		}

		var i:Int = _boundSources.length - 1;
		while (i >= 0)
		{
			var oldH = _boundSources[i];
			if (!currentHandles.contains(oldH))
			{
				unbindHandle(oldH);
				_boundSources.splice(i, 1);
			}
			i--;
		}

		for (h in currentHandles)
		{
			if (!_boundSources.contains(h))
			{
				try
				{
					if (AL.isSource(h))
					{
						while (AL.getError() != AL.NO_ERROR) {}
						AL.sourcei(h, AL.DIRECT_FILTER, _dryMuteFilter);
						var e1 = AL.getError();
						AL.source3i(h, AL.AUXILIARY_SEND_FILTER, _aux, 0, 0);
						var e2 = AL.getError();
						if (e1 != AL.NO_ERROR || e2 != AL.NO_ERROR)
							backend.DebugTrace.code('KP:BIND_ERR', 'direct=' + e1 + ' send=' + e2 + ' rate=' + rate);
						else
							backend.DebugTrace.code('KP:BIND_OK', 'rate=' + rate + ' coarse=' + coarse + ' fine=' + fine);
						_boundSources.push(h);
					}
				}
				catch (_:Dynamic) {}
			}
		}
		#end
	}

	public static function clear()
	{
		#if (lime_cffi && lime_openal)
		for (h in _boundSources)
			unbindHandle(h);
		_boundSources.resize(0);
		#end
	}
}
