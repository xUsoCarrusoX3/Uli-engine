package backend.animation;

import flixel.animation.FlxAnimationController;

@:keep
class PsychAnimSignal
{
	var _listeners:Array<Dynamic> = [];
	var _onceListeners:Array<Dynamic> = [];

	public function new() {}

	public function add(fn:Dynamic)
	{
		if (fn == null) return;
		for (f in _listeners)
			if (Reflect.compareMethods(f, fn)) return;
		_listeners.push(fn);
	}

	public function addOnce(fn:Dynamic)
	{
		if (fn == null) return;
		for (f in _onceListeners)
			if (Reflect.compareMethods(f, fn)) return;
		_onceListeners.push(fn);
	}

	public function remove(fn:Dynamic)
	{
		if (fn == null) return;
		var i:Int = _listeners.length - 1;
		while (i >= 0)
		{
			if (Reflect.compareMethods(_listeners[i], fn)) _listeners.splice(i, 1);
			i--;
		}
		i = _onceListeners.length - 1;
		while (i >= 0)
		{
			if (Reflect.compareMethods(_onceListeners[i], fn)) _onceListeners.splice(i, 1);
			i--;
		}
	}

	public function dispatch(?a1:Dynamic, ?a2:Dynamic, ?a3:Dynamic)
	{
		if (_listeners.length == 0 && _onceListeners.length == 0) return;
		var args:Array<Dynamic> = (a3 != null) ? [a1, a2, a3] : ((a2 != null) ? [a1, a2] : ((a1 != null) ? [a1] : []));
		inline function invoke(fn:Dynamic)
		{
			if (fn == null) return;
			try
			{
				Reflect.callMethod(null, fn, args);
			}
			catch (_:Dynamic)
			{
				try
				{
					Reflect.callMethod(null, fn, []);
				}
				catch (_:Dynamic) {}
			}
		}
		for (fn in _listeners.copy())
			invoke(fn);
		if (_onceListeners.length > 0)
		{
			var once = _onceListeners.copy();
			_onceListeners.resize(0);
			for (fn in once)
				invoke(fn);
		}
	}
}

class PsychAnimationController extends FlxAnimationController {
    public var followGlobalSpeed:Bool = true;
    public var onFrameChange(get, never):PsychAnimSignal;
    public var onFinish(get, never):PsychAnimSignal;
    var _onFrameChangeSignal:PsychAnimSignal = null;
    var _onFinishSignal:PsychAnimSignal = null;

    inline function get_onFrameChange():PsychAnimSignal
    {
        if (_onFrameChangeSignal == null) _onFrameChangeSignal = new PsychAnimSignal();
        return _onFrameChangeSignal;
    }

    inline function get_onFinish():PsychAnimSignal
    {
        if (_onFinishSignal == null) _onFinishSignal = new PsychAnimSignal();
        return _onFinishSignal;
    }

    public override function play(AnimName:String, Force:Bool = false, Reversed:Bool = false, Frame:Int = 0) {
        var prevName:String = (_curAnim != null) ? _curAnim.name : null;
        var prevFrame:Int = (_curAnim != null) ? _curAnim.curFrame : -1;
        super.play(AnimName, Force, Reversed, Frame);
        if (_onFrameChangeSignal != null && _curAnim != null && (_curAnim.name != prevName || _curAnim.curFrame != prevFrame || Force))
        {
            _onFrameChangeSignal.dispatch(_curAnim.name, _curAnim.curFrame, frameIndex);
        }
    }

    public override function update(elapsed:Float) {
        var prevName:String = (_curAnim != null) ? _curAnim.name : null;
        var prevFrame:Int = (_curAnim != null) ? _curAnim.curFrame : -1;
        var wasFinished:Bool = (_curAnim != null) ? _curAnim.finished : false;
		if (_curAnim != null) {
            var speed:Float = timeScale;
            if (followGlobalSpeed) speed *= FlxG.animationTimeScale;
			_curAnim.update(elapsed * speed);
		}
		else if (_prerotated != null) {
			_prerotated.angle = _sprite.angle;
		}
        if (_curAnim != null)
        {
            if (_onFrameChangeSignal != null && (_curAnim.name != prevName || _curAnim.curFrame != prevFrame))
                _onFrameChangeSignal.dispatch(_curAnim.name, _curAnim.curFrame, frameIndex);
            if (_onFinishSignal != null && _curAnim.finished && !wasFinished)
                _onFinishSignal.dispatch(_curAnim.name);
        }
	}
}