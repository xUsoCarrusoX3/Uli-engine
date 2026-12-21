package mobile;

#if android
import lime.system.JNI;
#end

class MobileHaptic
{
	#if android
	private static var _vibrateFn:Dynamic = null;
	private static var _initTried:Bool = false;
	#end

	public static function vibrate(durationMs:Int = 35, amplitude:Int = 180)
	{
		#if android
		if (durationMs <= 0 || (ClientPrefs.data != null && !ClientPrefs.data.vibration))
			return;

		try
		{
			if (!_initTried)
			{
				_initTried = true;
				_vibrateFn = JNI.createStaticMethod('com/ulisegas/ulisegasengine/MainActivity', 'triggerVibration', '(II)V');
			}
			if (_vibrateFn != null)
				_vibrateFn(durationMs, amplitude);
		}
		catch (_:Dynamic) {}
		#end
	}
}
