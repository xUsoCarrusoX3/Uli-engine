package shaders;

#if !shadercompat_standalone
import flixel.addons.display.FlxRuntimeShader;
#end

using StringTools;

typedef UniformDefault =
{
	name:String,
	type:String,
	floatValues:Array<Float>,
	intValues:Array<Int>,
	boolValues:Array<Bool>
}

private enum GlslTokKind
{
	TComment;
	TPP;
	TWS;
	TID;
	TFloat;
	TInt;
	TOP;
	TPunct;
	TOther;
	TEof;
}

private typedef GlslTok =
{
	kind:GlslTokKind,
	val:String,
	trivia:String
}

private typedef ExprNode =
{
	text:String,
	ty:String,
	isIntLit:Bool
}

class ShaderCompat
{
	static var fragCache:Map<String, String> = new Map();
	static var fragSafeCache:Map<String, String> = new Map();
	static var vertCache:Map<String, String> = new Map();
	static var mobileSanitizeCache:Map<String, String> = new Map();

	public static function sanitizeMobileGlsl(source:String):String
	{
		if (source == null || source.length == 0)
			return source;
		if (mobileSanitizeCache.exists(source))
			return mobileSanitizeCache.get(source);

		var out:String = source.replace('\r\n', '\n').replace('\r', '\n');
		// Strict GLSL ES 1.00 lexers reject non-ASCII bytes (e.g. accented comments) and can report 'no main()'
		var hasNonAscii = false;
		for (ci in 0...out.length) { if (out.charCodeAt(ci) > 127) { hasNonAscii = true; break; } }
		if (hasNonAscii)
		{
			var asciiBuf = new StringBuf();
			for (ci in 0...out.length)
			{
				var cc = out.charCodeAt(ci);
				asciiBuf.addChar(cc <= 127 ? cc : ' '.code);
			}
			out = asciiBuf.toString();
		}
		if (out.length > 0 && out.charCodeAt(out.length - 1) != '\n'.code)
			out += '\n';
		if (out.indexOf('e-10') >= 0 || out.indexOf('E-10') >= 0 || out.indexOf('e-9') >= 0 || out.indexOf('E-9') >= 0)
			out = ~/\b1(?:\.0*)?[eE]-(?:10|9)\b/g.replace(out, '1.0e-4');
		if (out.indexOf('mat4(0)') >= 0)
			out = out.replace('mat4(0)', 'mat4(0.0)');
		// Strict GLSL ES preprocessors can fail on compound !defined(GL_ES) && __VERSION__ >= 130
		if (out.indexOf('!defined(GL_ES)') >= 0 && out.indexOf('__VERSION__') >= 0)
			out = ~/#if\s+!defined\s*\(\s*GL_ES\s*\)\s*&&\s*__VERSION__\s*>=\s*130\b/g.replace(out, '#ifndef GL_ES\n#if __VERSION__ >= 130');
		if (out.indexOf('#ifndef GL_ES\n#if __VERSION__ >= 130') >= 0)
		{
			// balance the extra nested #if with a second #endif right after the matching block when missing
			var idxNest = out.indexOf('#ifndef GL_ES\n#if __VERSION__ >= 130');
			var endIdx = out.indexOf('#endif', idxNest);
			if (endIdx >= 0 && out.indexOf('#endif', endIdx + 6) < 0 || (endIdx >= 0 && out.indexOf('#endif', endIdx + 6) >= endIdx + 20))
				out = out.substr(0, endIdx + 6) + '\n#endif' + out.substr(endIdx + 6);
		}
		// Old GLSL ES 1.00 GPUs (Mali-400/T7xx, Adreno 3xx, PowerVR) crash on:
		// 1) bare `precision highp float;` when GL_FRAGMENT_PRECISION_HIGH is absent
		// 2) `vec3(0)` / `mat4(1)` single-int constructors & float `5.0f` suffixes
		// 3) `#extension` placed after `precision` or any non-preprocessor token
		if (out.indexOf('precision highp float;') >= 0 && out.indexOf('GL_FRAGMENT_PRECISION_HIGH') < 0)
		{
			out = ~/(^|\n)[ \t]*precision[ \t]+highp[ \t]+float[ \t]*;/g.replace(out, '$1#ifdef GL_FRAGMENT_PRECISION_HIGH\nprecision highp float;\n#else\nprecision mediump float;\n#endif');
		}
		else if (out.indexOf('precision highp float;') >= 0)
		{
			// Guard any extra bare `precision highp float;` appearing outside the #ifdef GL_FRAGMENT_PRECISION_HIGH block
			var pLines = out.split('\n');
			var inHighpIf = 0;
			var pChanged = false;
			for (pi in 0...pLines.length)
			{
				var pl = pLines[pi].trim();
				if (pl.indexOf('#ifdef GL_FRAGMENT_PRECISION_HIGH') == 0 || pl.indexOf('#if defined(GL_FRAGMENT_PRECISION_HIGH)') == 0)
					inHighpIf++;
				else if (pl.indexOf('#endif') == 0 && inHighpIf > 0)
					inHighpIf--;
				else if (inHighpIf == 0 && ~/^precision\s+highp\s+float\s*;/.match(pl))
				{
					pLines[pi] = '#ifdef GL_FRAGMENT_PRECISION_HIGH\nprecision highp float;\n#else\nprecision mediump float;\n#endif';
					pChanged = true;
				}
			}
			if (pChanged) out = pLines.join('\n');
		}
		if (out.indexOf('(') >= 0)
		{
			out = ~/\b(mat[234]|vec[234])\s*\(\s*(\d+)\s*\)/g.replace(out, '$1($2.0)');
		}
		if (out.indexOf('f') >= 0 || out.indexOf('F') >= 0)
		{
			var fLines = out.split('\n');
			var fChanged = false;
			var fDecRe = ~/(^|[^0-9A-Za-z_.])(\d+\.\d*|\.\d+)([eE][+-]?\d+)?[fF]\b/g;
			var fIntRe = ~/(^|[^0-9A-Za-z_.])(\d+)([eE][+-]?\d+)?[fF]\b/g;
			for (fi in 0...fLines.length)
			{
				var fl = fLines[fi];
				var fc = fl.indexOf('//');
				var fCode = fc >= 0 ? fl.substr(0, fc) : fl;
				var fCmt = fc >= 0 ? fl.substr(fc) : '';
				var fNew = fDecRe.replace(fCode, '$1$2$3');
				fNew = fIntRe.replace(fNew, '$1$2.0$3');
				if (fNew != fCode) { fLines[fi] = fNew + fCmt; fChanged = true; }
			}
			if (fChanged) out = fLines.join('\n');
		}

		var derivHdrToPrepend = '';
		if ((out.indexOf('fwidth(') >= 0 || out.indexOf('dFdx(') >= 0 || out.indexOf('dFdy(') >= 0)
			&& out.indexOf('GL_OES_standard_derivatives') < 0
			&& out.indexOf('HAS_DERIVATIVES') < 0)
		{
			derivHdrToPrepend = "#ifdef GL_ES\n#ifdef GL_OES_standard_derivatives\n#extension GL_OES_standard_derivatives : enable\n#else\n#define dFdx(v) ((v)*0.0)\n#define dFdy(v) ((v)*0.0)\n#define fwidth(v) ((v)*0.0)\n#endif\n#endif\n";
		}

		// strict GLSL ES 1.00 forbids float * int inside #define macros (e.g. #define TWO_PI (PI*2) in bloom.frag)
		if (out.indexOf('#define') >= 0)
		{
			var dLines = out.split('\n');
			var dChanged = false;
			var piMulR = ~/\b(PI|TWO_PI|HALF_PI|TAU|M_PI|Pi)\s*(\*|\/)\s*(\d+)(?![0-9A-Za-z_.])/g;
			var piMulL = ~/(^|[^0-9A-Za-z_.])(\d+)(?![0-9A-Za-z_.])(\s*(\*|\/)\s*(?:PI|TWO_PI|HALF_PI|TAU|M_PI|Pi)\b)/g;
			var flMulR = ~/(\d+\.\d*|\.\d+)(\s*(\*|\/)\s*)(\d+)(?![0-9A-Za-z_.])/g;
			var flMulL = ~/(^|[^0-9A-Za-z_.])(\d+)(?![0-9A-Za-z_.])(\s*(\*|\/)\s*(?:\d+\.\d*|\.\d+))/g;
			for (li in 0...dLines.length)
			{
				var ln = dLines[li];
				if (!~/^\s*#\s*define\b/.match(ln)) continue;
				var cmtIdx = ln.indexOf('//');
				var codePart = cmtIdx >= 0 ? ln.substr(0, cmtIdx) : ln;
				var cmtPart = cmtIdx >= 0 ? ln.substr(cmtIdx) : '';
				var fixed = piMulR.replace(codePart, '$1$2$3.0');
				fixed = piMulL.replace(fixed, '$1$2.0$3');
				fixed = flMulR.replace(fixed, '$1$2$4.0');
				fixed = flMulL.replace(fixed, '$1$2.0$3');
				if (fixed != codePart) { dLines[li] = fixed + cmtPart; dChanged = true; }
			}
			if (dChanged) out = dLines.join('\n');
		}

		// strict GLSL ES 1.00 forbids float / uniform int (e.g. 1.0 / quality in bloom.frag)
		if (out.indexOf('uniform') >= 0 && out.indexOf(' int ') >= 0)
		{
			var uIntRe = ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?int\s+([A-Za-z_]\w*)\s*;/g;
			var uPos = 0;
			while (uIntRe.matchSub(out, uPos))
			{
				var uname:String = uIntRe.matched(1);
				var fDivU = new EReg('(\\d+\\.\\d*|\\.\\d+)(\\s*\\/\\s*)' + uname + '\\b', 'g');
				out = fDivU.replace(out, '$1$2float(' + uname + ')');
				var mpU = uIntRe.matchedPos();
				uPos = mpU.pos + mpU.len;
			}
		}

		// strict GLSL ES 1.00 forbids float / const int (e.g. sumcol.a / num_iter in BarrelBlurEffect)
		if (out.indexOf('const int ') >= 0)
		{
			var declRe = ~/\bconst\s+int\s+([A-Za-z_]\w*)\s*=/g;
			var dPos = 0;
			var intConsts:Array<String> = [];
			while (declRe.matchSub(out, dPos))
			{
				var cname:String = declRe.matched(1);
				if (!intConsts.contains(cname)) intConsts.push(cname);
				var mp = declRe.matchedPos();
				dPos = mp.pos + mp.len;
			}
			for (cname in intConsts)
			{
				var divRe = new EReg('(\\/\\s*)' + cname + '\\b', 'g');
				out = divRe.replace(out, '$1float(' + cname + ')');
			}
		}

		if (out.indexOf('pow') >= 0 && out.indexOf('__uli_pow') < 0)
		{
			var rewritten = rewritePowCallsOutsideComments(out);
			if (rewritten != out)
			{
				var helpers =
					"float __uli_pow(float b, float e) { return (e == 0.0) ? 1.0 : ((b <= 0.0) ? 0.0 : pow(b, e)); }\n" +
					"float __uli_pow(float b, int e) { return __uli_pow(b, float(e)); }\n" +
					"vec2 __uli_pow(vec2 b, vec2 e) { return pow(max(b, vec2(0.00001)), e); }\n" +
					"vec2 __uli_pow(vec2 b, float e) { return pow(max(b, vec2(0.00001)), vec2(e)); }\n" +
					"vec3 __uli_pow(vec3 b, vec3 e) { return pow(max(b, vec3(0.00001)), e); }\n" +
					"vec3 __uli_pow(vec3 b, float e) { return pow(max(b, vec3(0.00001)), vec3(e)); }\n" +
					"vec2 __uli_pow(vec2 b, int e) { return pow(max(b, vec2(0.00001)), vec2(float(e))); }\n" +
					"vec3 __uli_pow(vec3 b, int e) { return pow(max(b, vec3(0.00001)), vec3(float(e))); }\n" +
					"vec4 __uli_pow(vec4 b, vec4 e) { return pow(max(b, vec4(0.00001)), e); }\n" +
					"vec4 __uli_pow(vec4 b, float e) { return pow(max(b, vec4(0.00001)), vec4(e)); }\n" +
					"vec4 __uli_pow(vec4 b, int e) { return pow(max(b, vec4(0.00001)), vec4(float(e))); }\n";
				var hdrEnd:Int = rewritten.indexOf('#endif\n\n');
				if (hdrEnd >= 0 && hdrEnd < 240)
				{
					var ins:Int = hdrEnd + 8;
					out = rewritten.substr(0, ins) + helpers + rewritten.substr(ins);
				}
				else
				{
					out = helpers + rewritten;
				}
			}
		}

		// Hoist all #extension directives (and injected OES_standard_derivatives guard) before `precision` / code
		// per GLSL ES 1.00 spec (strictly required on older Mali/Adreno/PowerVR GPUs).
		var hoistedExts:Array<String> = [];
		if (out.indexOf('#extension') >= 0)
		{
			var eLines = out.split('\n');
			var keptLines:Array<String> = [];
			var seenExts:Map<String, Bool> = new Map();
			var extNameRe = ~/^#\s*extension\s+([A-Za-z_]\w*)\s*:\s*(enable|require|warn|disable)/;
			for (ei in 0...eLines.length)
			{
				var el = eLines[ei];
				var et = el.trim();
				if (~/^#\s*extension\b/.match(et))
				{
					if (extNameRe.match(et))
					{
						var extName = extNameRe.matched(1);
						if (!seenExts.exists(extName))
						{
							seenExts.set(extName, true);
							if (extName == 'GL_OES_standard_derivatives')
								hoistedExts.push('#ifdef GL_ES\n#ifdef GL_OES_standard_derivatives\n#extension GL_OES_standard_derivatives : enable\n#else\n#define dFdx(v) ((v)*0.0)\n#define dFdy(v) ((v)*0.0)\n#define fwidth(v) ((v)*0.0)\n#endif\n#endif');
							else
								hoistedExts.push('#ifdef GL_ES\n#extension ' + extName + ' : warn\n#endif');
						}
					}
					else
					{
						hoistedExts.push('#ifdef GL_ES\n' + et + '\n#endif');
					}
					continue;
				}
				keptLines.push(el);
			}
			if (hoistedExts.length > 0)
				out = keptLines.join('\n');
		}
		var topPrefix = derivHdrToPrepend + (hoistedExts.length > 0 ? (hoistedExts.join('\n') + '\n') : '');
		if (topPrefix.length > 0)
		{
			var verRe = ~/^([ \t]*#\s*version[^\n]*\n)/;
			if (verRe.match(out))
			{
				var vm = verRe.matchedPos();
				out = out.substr(0, vm.pos + vm.len) + topPrefix + out.substr(vm.pos + vm.len);
			}
			else
			{
				out = topPrefix + out;
			}
		}

		mobileSanitizeCache.set(source, out);
		return out;
	}

	public static function sanitizeMobileVertexGlsl(source:String):String
	{
		if (source == null || source.length == 0)
			return source;
		if (source.indexOf('gl_Position') < 0 || source.indexOf('__uli_zclamp') >= 0)
			return source;
		if (source.indexOf('perspectiveMatrix') < 0 && source.indexOf('viewMatrix') < 0
			&& source.indexOf('projectionMatrix') < 0 && source.indexOf('projMatrix') < 0)
			return source;
		var re = ~/gl_Position\s*=\s*([^;]+);/g;
		var out = re.replace(source, '{ gl_Position = $1; gl_Position.z = (gl_Position.w > 0.0) ? clamp(gl_Position.z, -gl_Position.w * 0.999, gl_Position.w * 0.999) : gl_Position.z; /*__uli_zclamp*/ }');
		return out;
	}

	static function rewritePowCallsOutsideComments(src:String):String
	{
		var buf = new StringBuf();
		var i = 0;
		var n:Int = src.length;
		var changed = false;
		inline function isIdent(ch:Int):Bool
		{
			return (ch >= 'a'.code && ch <= 'z'.code)
				|| (ch >= 'A'.code && ch <= 'Z'.code)
				|| (ch >= '0'.code && ch <= '9'.code)
				|| ch == '_'.code;
		}
		while (i < n)
		{
			var c:Int = src.charCodeAt(i);
			if (c == '/'.code && i + 1 < n && src.charCodeAt(i + 1) == '/'.code)
			{
				var nl:Int = src.indexOf('\n', i);
				if (nl < 0)
				{
					buf.add(src.substr(i));
					break;
				}
				buf.add(src.substr(i, nl - i + 1));
				i = nl + 1;
				continue;
			}
			if (c == '/'.code && i + 1 < n && src.charCodeAt(i + 1) == '*'.code)
			{
				var endC:Int = src.indexOf('*/', i + 2);
				if (endC < 0)
				{
					buf.add(src.substr(i));
					break;
				}
				buf.add(src.substr(i, endC + 2 - i));
				i = endC + 2;
				continue;
			}
			if (c == 'p'.code && i + 3 <= n && src.charCodeAt(i + 1) == 'o'.code && src.charCodeAt(i + 2) == 'w'.code)
			{
				var prevOk = (i == 0) || (!isIdent(src.charCodeAt(i - 1)) && src.charCodeAt(i - 1) != '.'.code);
				var afterIdx:Int = i + 3;
				if (prevOk && (afterIdx >= n || !isIdent(src.charCodeAt(afterIdx))))
				{
					var j:Int = afterIdx;
					while (j < n && (src.charCodeAt(j) == ' '.code || src.charCodeAt(j) == '\t'.code))
						j++;
					if (j < n && src.charCodeAt(j) == '('.code)
					{
						buf.add('__uli_pow');
						i = afterIdx;
						changed = true;
						continue;
					}
				}
			}
			buf.addChar(c);
			i++;
		}
		return changed ? buf.toString() : src;
	}

	static final FLOAT_LIKE:Map<String, Bool> = [
		'float' => true,
		'vec2' => true,
		'vec3' => true,
		'vec4' => true,
		'mat2' => true,
		'mat3' => true,
		'mat4' => true
	];

	static final VEC_MAT_TYPES:Map<String, Bool> = [
		'vec2' => true,
		'vec3' => true,
		'vec4' => true,
		'mat2' => true,
		'mat3' => true,
		'mat4' => true
	];

	static final FLOAT_ONLY_BUILTINS:Map<String, Bool> = [
		'radians' => true, 'degrees' => true,
		'sin' => true, 'cos' => true, 'tan' => true,
		'asin' => true, 'acos' => true, 'atan' => true,
		'pow' => true, 'exp' => true, 'log' => true, 'exp2' => true, 'log2' => true,
		'sqrt' => true, 'inversesqrt' => true,
		'floor' => true, 'ceil' => true, 'fract' => true, 'mod' => true,
		'step' => true, 'smoothstep' => true,
		'length' => true, 'distance' => true, 'dot' => true, 'cross' => true, 'normalize' => true,
		'faceforward' => true, 'reflect' => true, 'refract' => true,
		'round' => true, 'trunc' => true,
		'dFdx' => true, 'dFdy' => true, 'fwidth' => true,
		'sinh' => true, 'cosh' => true, 'tanh' => true,
		'asinh' => true, 'acosh' => true, 'atanh' => true
	];

	static final BASE_TYPES:Map<String, Bool> = [
		'void' => true, 'float' => true, 'int' => true, 'bool' => true,
		'vec2' => true, 'vec3' => true, 'vec4' => true,
		'ivec2' => true, 'ivec3' => true, 'ivec4' => true,
		'bvec2' => true, 'bvec3' => true, 'bvec4' => true,
		'mat2' => true, 'mat3' => true, 'mat4' => true,
		'sampler2D' => true, 'samplerCube' => true
	];

	static final DECL_TYPES:Map<String, Bool> = [
		'float' => true, 'int' => true, 'bool' => true,
		'vec2' => true, 'vec3' => true, 'vec4' => true,
		'ivec2' => true, 'ivec3' => true, 'ivec4' => true,
		'bvec2' => true, 'bvec3' => true, 'bvec4' => true,
		'mat2' => true, 'mat3' => true, 'mat4' => true,
		'sampler2D' => true, 'samplerCube' => true
	];

	static final QUALIFIERS:Map<String, Bool> = [
		'const' => true, 'uniform' => true, 'varying' => true, 'attribute' => true,
		'in' => true, 'out' => true, 'inout' => true,
		'lowp' => true, 'mediump' => true, 'highp' => true
	];

	static final PRECS:Map<String, Int> = [
		',' => 0,
		'=' => 1, '+=' => 1, '-=' => 1, '*=' => 1, '/=' => 1,
		'?' => 2,
		'||' => 3, '&&' => 4,
		'|' => 5, '^' => 6, '&' => 7,
		'==' => 8, '!=' => 8,
		'<' => 9, '>' => 9, '<=' => 9, '>=' => 9,
		'<<' => 10, '>>' => 10,
		'+' => 11, '-' => 11,
		'*' => 12, '/' => 12, '%' => 12
	];

	public static function transpileFragment(source:String, allowMicroOpt:Bool = true):String { return source; }
	public static function transpileFragmentFallback(source:String):String
	{
		var out:String = OLD_transpileFragment(source, false);
		if (out != null && out.length > 0)
		{
			// normalize bare trailing/leading dot floats (e.g. 0.*.002, 1.-, .03) for strict GLSL lexers
			out = ~/(^|[^0-9A-Za-z_.])\.(\d+)/g.map(out, function(r) return r.matched(1) + '0.' + r.matched(2));
			out = ~/(\d+)\.(?![0-9A-Za-z_.])/g.map(out, function(r) return r.matched(1) + '.0');
		}
		if (out != null && out.indexOf('const int ') >= 0)
		{
			// cast const ints in float division for GLSL ES 1.00
			var declRe = ~/\bconst\s+int\s+([A-Za-z_]\w*)\s*=/g;
			var pos = 0;
			var intConsts:Array<String> = [];
			while (declRe.matchSub(out, pos))
			{
				var cname:String = declRe.matched(1);
				if (!intConsts.contains(cname)) intConsts.push(cname);
				var mp = declRe.matchedPos();
				pos = mp.pos + mp.len;
			}
			for (cname in intConsts)
			{
				var divRe = new EReg('(\\/\\s*)' + cname + '\\b', 'g');
				out = divRe.replace(out, '$1float(' + cname + ')');
			}
		}
		return out;
	}
	public static function OLD_transpileFragment(source:String, allowMicroOpt:Bool = true):String
	{
		if (source == null)
			return null;
		var cache = allowMicroOpt ? fragCache : fragSafeCache;
		if (cache.exists(source))
			return cache.get(source);

		var result:String = transpileInternal(source, true, allowMicroOpt);
		cache.set(source, result);
		return result;
	}

	public static function transpileVertex(source:String):String
	{
		if (source == null)
			return null;
		if (vertCache.exists(source))
			return vertCache.get(source);

		var result:String = transpileInternal(source, false, false);
		vertCache.set(source, result);
		return result;
	}

	public static function extractUniformDefaults(source:String):Array<UniformDefault>
	{
		var out:Array<UniformDefault> = [];
		if (source == null)
			return out;

		var clean:String = stripComments(source.replace('\r\n', '\n'));
		var re = ~/uniform\s+(?:(?:lowp|mediump|highp)\s+)?(float|int|bool|vec2|vec3|vec4)\s+([^;]+);/g;
		var pos = 0;
		while (re.matchSub(clean, pos))
		{
			var ty:String = re.matched(1);
			var declList:String = re.matched(2);
			for (part in splitTopLevelCommas(declList))
			{
				var eqIdx:Int = part.indexOf('=');
				if (eqIdx > 0)
				{
					var name = part.substr(0, eqIdx).trim();
					var expr = part.substr(eqIdx + 1).trim();
					if (~/^[A-Za-z_]\w*$/.match(name))
					{
						var def:UniformDefault = parseDefaultExpr(name, ty, expr);
						if (def != null)
							out.push(def);
					}
				}
			}
			var mp = re.matchedPos();
			pos = mp.pos + mp.len;
		}
		var hasIResDef = false;
		for (d in out)
		{
			if (d.name == 'iResolution')
			{
				hasIResDef = true;
				break;
			}
		}
		if (!hasIResDef)
		{
			var iResReg = ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?(vec2|vec3)\s+iResolution\b/;
			if (iResReg.match(clean))
			{
				var m = iResReg.matched(1);
				if (m == 'vec2')
				{
					out.push({
						name: 'iResolution',
						type: 'vec2',
						floatValues: [1280.0, 720.0],
						intValues: [],
						boolValues: []
					});
				}
				else if (m == 'vec3')
				{
					out.push({
						name: 'iResolution',
						type: 'vec3',
						floatValues: [1280.0, 720.0, 1.0],
						intValues: [],
						boolValues: []
					});
				}
			}
		}
		var hasDondur = false;
		var hasZoom = false;
		for (d in out)
		{
			if (d.name == 'dondur') hasDondur = true;
			if (d.name == 'zoom') hasZoom = true;
		}
		if (!hasDondur && ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+dondur\b/.match(clean))
		{
			out.push({
				name: 'dondur',
				type: 'float',
				floatValues: [2.0],
				intValues: [],
				boolValues: []
			});
		}
		if (!hasZoom && ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+zoom\b/.match(clean))
		{
			out.push({
				name: 'zoom',
				type: 'float',
				floatValues: [1.0],
				intValues: [],
				boolValues: []
			});
		}

		var hasTexSizeDef = false;
		for (d in out) if (d.name == 'openfl_TextureSize') { hasTexSizeDef = true; break; }
		if (!hasTexSizeDef && ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?vec2\s+openfl_TextureSize\b/.match(clean))
		{
			out.push({
				name: 'openfl_TextureSize',
				type: 'vec2',
				floatValues: [1280.0, 720.0],
				intValues: [],
				boolValues: []
			});
		}

		var hasAlphaDef = false;
		for (d in out) if (d.name == 'alpha') { hasAlphaDef = true; break; }
		if (!hasAlphaDef && ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+alpha\b/.match(clean))
		{
			out.push({
				name: 'alpha',
				type: 'float',
				floatValues: [0.0],
				intValues: [],
				boolValues: []
			});
		}

		var hasRGBOffset = false;
		for (d in out) if (d.name == 'rOffset' || d.name == 'gOffset' || d.name == 'bOffset') { hasRGBOffset = true; break; }
		if (!hasRGBOffset && ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+rOffset\b/.match(clean))
		{
			out.push({ name: 'rOffset', type: 'float', floatValues: [0.003], intValues: [], boolValues: [] });
			out.push({ name: 'gOffset', type: 'float', floatValues: [0.0], intValues: [], boolValues: [] });
			out.push({ name: 'bOffset', type: 'float', floatValues: [-0.003], intValues: [], boolValues: [] });
		}
		// ColorOverrideEffect.frag multiplies `spritecolor.rgb *= vec3(red, green, blue)` without vignette `size`/`strength`;
		// default red/green/blue to 1.0 so the screen is never pitch-black before Lua sets them
		var hasRedDef = false;
		var hasGreenDef = false;
		var hasBlueDef = false;
		for (d in out)
		{
			if (d.name == 'red') hasRedDef = true;
			else if (d.name == 'green') hasGreenDef = true;
			else if (d.name == 'blue') hasBlueDef = true;
		}
		if (!hasRedDef && !hasGreenDef && !hasBlueDef
			&& ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+red\b/.match(clean)
			&& ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+green\b/.match(clean)
			&& ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+blue\b/.match(clean)
			&& !~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+(?:size|strength|prob| Darkness)\b/.match(clean)
			&& (clean.indexOf('* red') >= 0 || clean.indexOf('*= red') >= 0 || clean.indexOf('*red') >= 0 || clean.indexOf('*=red') >= 0))
		{
			for (chName in ['red', 'green', 'blue'])
			{
				out.push({
					name: chName,
					type: 'float',
					floatValues: [1.0],
					intValues: [],
					boolValues: []
				});
			}
		}
		// bloom.frag multiplies color.rgb *= contrast
		var hasContrastDef = false;
		for (d in out)
			if (d.name == 'contrast') hasContrastDef = true;
		if (!hasContrastDef
			&& ~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+contrast\b/.match(clean)
			&& (clean.indexOf('*= contrast') >= 0 || clean.indexOf('* contrast') >= 0))
		{
			out.push({
				name: 'contrast',
				type: 'float',
				floatValues: [1.0],
				intValues: [],
				boolValues: []
			});
		}
		return out;
	}

	public static function normalizeGLDataSource(source:String):String
	{
		if (source == null)
			return '';
		var clean:String = stripComments(source.replace('\r\n', '\n'));
		var declRe = ~/\b(uniform|attribute)\s+(?:(?:lowp|mediump|highp)\s+)?([A-Za-z_]\w*)\s+([^;{}]+);/g;
		var out = new StringBuf();
		var pos = 0;
		while (declRe.matchSub(clean, pos))
		{
			var qual:String = declRe.matched(1);
			var ty:String = declRe.matched(2);
			var rest:String = declRe.matched(3);
			for (part in splitTopLevelCommas(rest))
			{
				var eqIdx:Int = part.indexOf('=');
				var lhs = (eqIdx >= 0 ? part.substr(0, eqIdx) : part).trim();
				var brIdx:Int = lhs.indexOf('[');
				if (brIdx >= 0)
					lhs = lhs.substr(0, brIdx).trim();
				if (~/^[A-Za-z_]\w*$/.match(lhs))
				{
					out.add(qual);
					out.add(' ');
					out.add(ty);
					out.add(' ');
					out.add(lhs);
					out.add(';\n');
				}
			}
			var mp = declRe.matchedPos();
			pos = mp.pos + mp.len;
		}
		return out.toString();
	}

	static function splitTopLevelCommas(s:String):Array<String>
	{
		var res:Array<String> = [];
		var dp = 0;
		var db = 0;
		var start = 0;
		for (i in 0...s.length)
		{
			var c = s.charCodeAt(i);
			if (c == '('.code) dp++;
			else if (c == ')'.code && dp > 0) dp--;
			else if (c == '['.code) db++;
			else if (c == ']'.code && db > 0) db--;
			else if (c == ','.code && dp == 0 && db == 0)
			{
				res.push(s.substr(start, i - start));
				start = i + 1;
			}
		}
		res.push(s.substr(start));
		return res;
	}

	public static function applyUniformDefaults(shader:#if shadercompat_standalone Dynamic #else FlxRuntimeShader #end, defaults:Array<UniformDefault>)
	{
		if (shader == null || defaults == null || defaults.length == 0)
			return;

		for (d in defaults)
		{
			try
			{
				switch (d.type)
				{
					case 'float':
						if (d.floatValues.length > 0)
							shader.setFloat(d.name, d.floatValues[0]);
					case 'vec2' | 'vec3' | 'vec4':
						if (d.floatValues.length > 0)
							shader.setFloatArray(d.name, d.floatValues);
					case 'int':
						if (d.intValues.length > 0)
							shader.setInt(d.name, d.intValues[0]);
					case 'bool':
						if (d.boolValues.length > 0)
							shader.setBool(d.name, d.boolValues[0]);
				}
			}
			catch (_:Dynamic) {}
		}
	}

	static function parseDefaultExpr(name:String, ty:String, expr:String):UniformDefault
	{
		expr = expr.replace('f', '').replace('F', '').trim();
		var fVals:Array<Float> = [];
		var iVals:Array<Int> = [];
		var bVals:Array<Bool> = [];

		switch (ty)
		{
			case 'bool':
				if (expr == 'true' || expr == 'false')
					bVals.push(expr == 'true');
				else
					return null;
			case 'int':
				var iv = Std.parseInt(expr);
				if (iv == null)
					return null;
				iVals.push(iv);
			case 'float':
				var fv = Std.parseFloat(expr);
				if (Math.isNaN(fv))
					return null;
				fVals.push(fv);
			case 'vec2' | 'vec3' | 'vec4':
				var need:Int = Std.parseInt(ty.substr(3));
				var m = new EReg('^' + ty + '\\s*\\(([^)]*)\\)$', '');
				if (!m.match(expr))
					return null;
				var parts = m.matched(1).split(',');
				for (p in parts)
				{
					var v = Std.parseFloat(p.trim());
					if (Math.isNaN(v))
						return null;
					fVals.push(v);
				}
				if (fVals.length == 1 && need > 1)
				{
					var single = fVals[0];
					while (fVals.length < need)
						fVals.push(single);
				}
				if (fVals.length != need)
					return null;
			default:
				return null;
		}
		return {
			name: name,
			type: ty,
			floatValues: fVals,
			intValues: iVals,
			boolValues: bVals
		};
	}

	public static function isScreenOverlayVignetteShader(src:String):Bool
	{
		if (src == null || src.length == 0)
			return false;
		var low = src.toLowerCase();
		if (low.indexOf('openfl_texturecoordv') < 0 && low.indexOf('fragcoord') < 0)
			return false;
		// never alter coordinate-warping, blur, CRT, or scanline shaders
		if (low.indexOf('mirror') >= 0 || low.indexOf('barrel') >= 0 || low.indexOf('mosaic') >= 0
			|| low.indexOf('scanline') >= 0 || low.indexOf('waveburst') >= 0 || low.indexOf('chromatic') >= 0)
			return false;
		// only match explicit screen-border vignettes or top/bottom cinematic bars
		var isVig = (low.indexOf('vignette') >= 0 || low.indexOf('vigu') >= 0 || low.indexOf('sizevig') >= 0
			|| (low.indexOf('followalpha') >= 0 && low.indexOf('sin(') >= 0));
		var isBars = (~/uv\.y\s*</.match(low) && ~/uv\.y\s*>/.match(low));
		if (!isVig && !isBars)
			return false;
		return ~/((?:flixel_)?texture2D)\s*\(\s*bitmap\s*,/.match(src);
	}

	static function applyWideHudOverlayRemap(src:String):String
	{
		return src;
	}

	static function transpileInternal(src:String, isFragment:Bool, allowMicroOpt:Bool = true):String
	{
		src = backend.CoolUtil.stripBom(src);
		src = src.replace('\r\n', '\n');

		var tokens = tokenize(src);
		tokens = cleanPreprocessor(tokens);

		var codeNC = joinNonComments(tokens);
		var hasPragmaHeader = ~/#\s*pragma\s+header\b/.match(codeNC);
		var hasOpenflDecls = ~/\b(?:varying|attribute|uniform)\s+[^\n;]*\b(?:openfl_|vTexCoord)\b/.match(codeNC);

		// standard matrix alias replacements: mat2x2 -> mat2, mat3x3 -> mat3, mat4x4 -> mat4
		for (t in tokens)
		{
			if (t.kind == TID)
			{
				if (t.val == 'mat2x2') t.val = 'mat2';
				else if (t.val == 'mat3x3') t.val = 'mat3';
				else if (t.val == 'mat4x4') t.val = 'mat4';
			}
		}

		var hasRealMain = ~/\bvoid\s+main\s*\(/.match(codeNC);
		var mainImgRe = ~/\bvoid\s+mainImage\s*\(([^)]*)\)/;
		var hasMainImg = mainImgRe.match(codeNC);
		var mainImgParams = hasMainImg ? mainImgRe.matched(1).trim() : '';
		var mainImgHasArgs = hasMainImg && mainImgParams.length > 0 && mainImgParams != 'void';

		// prevent #define mainImage main / #define fragColor gl_FragColor colliding with mainImage
		if (isFragment && mainImgHasArgs && !hasRealMain)
		{
			var cleaned:Array<GlslTok> = [];
			for (t in tokens)
			{
				if (t.kind == TPP && (~/#\s*define\s+mainImage\s+main\b/.match(t.val) || ~/#\s*define\s+fragColor\s+gl_FragColor\b/.match(t.val)))
					continue;
				cleaned.push(t);
			}
			tokens = cleaned;
			codeNC = joinNonComments(tokens);
		}

		var hasMain = hasRealMain || ~/#\s*define\s+mainImage\s+main\b/.match(codeNC);
		var hasUserTextureFn = ~/\b(?:vec4|vec3|vec2|float)\s+texture\s*\(/.match(codeNC);
		var hasDefineTexture = ~/#\s*define\s+texture\b/.match(codeNC);

		// rewrite texture(...) -> flixel_texture2D(...) (or texture2D in vertex) if not #defined/redeclared
		if (!hasUserTextureFn && !hasDefineTexture)
		{
			var sig = sigIndices(tokens);
			for (pos in 0...sig.length)
			{
				var idx = sig[pos];
				if (tokens[idx].kind == TID && tokens[idx].val == 'texture')
				{
					if (pos + 1 < sig.length && tokens[sig[pos + 1]].kind == TPunct && tokens[sig[pos + 1]].val == '(')
						tokens[idx].val = isFragment ? 'flixel_texture2D' : 'texture2D';
				}
			}
		}

		if (isFragment)
			guardTextureSizeAxis(tokens);

		codeNC = joinNonComments(tokens);

		// auto-fix implicit casts for common vectors: vec2(i) -> vec2(float(i))
		if (~/\bvec[234]\s*\(/.match(codeNC))
		{
			var raw = joinAll(tokens);
			raw = ~/\b(vec[234])\s*\(\s*([A-Za-z_]\w*)\s*\)/g.map(raw, function(r) { return r.matched(1) + '(float(' + r.matched(2) + '))'; });
			raw = ~/\b(vec[234])\s*\(\s*([0-9]+)\s*\)/g.replace(raw, '$1($2.0)');
			tokens = tokenize(raw);
			codeNC = joinNonComments(tokens);
		}

		if (codeNC.indexOf('mat3x2') >= 0)
		{
			var tmpSrc = rewriteMat3x2(joinAll(tokens));
			tokens = tokenize(tmpSrc);
			codeNC = joinNonComments(tokens);
		}
		if (codeNC.indexOf('mat2') >= 0 && codeNC.indexOf('vec2') >= 0)
		{
			var tmpMat2 = rewriteMat2Vec2(joinAll(tokens));
			tokens = tokenize(tmpMat2);
			codeNC = joinNonComments(tokens);
		}

		var usesFlixelTex3Arg = false;
		if (isFragment)
		{
			var texRe = hasDefineTexture ? ~/\b(?:flixel_texture2D|texture)\s*\(/g : ~/\bflixel_texture2D\s*\(/g;
			var searchPos = 0;
			while (texRe.matchSub(codeNC, searchPos))
			{
				var mp = texRe.matchedPos();
				var p = mp.pos + mp.len;
				var d = 1;
				var commas = 0;
				while (p < codeNC.length && d > 0)
				{
					var ch = codeNC.charAt(p);
					if (ch == '(') d++;
					else if (ch == ')') d--;
					else if (ch == ',' && d == 1) commas++;
					p++;
				}
				if (commas >= 2)
				{
					usesFlixelTex3Arg = true;
					break;
				}
				searchPos = mp.pos + mp.len;
			}
		}

		// top-level transformation: uniform init removal, non-const global init hoisting, array initializers
		var declTypes:Map<String, String> = new Map();
		var initsForMain:Array<String> = [];
		tokens = rewriteTopLevelDecls(tokens, codeNC, declTypes, initsForMain);

		var result = joinAll(tokens);
		codeNC = joinNonComments(tokens);

		// header / polyfill / ShaderToy compatibility injections
		if (isFragment)
		{
			var headerInject:Array<String> = [];
			if (!hasPragmaHeader && !hasOpenflDecls)
				headerInject.push('#pragma header');
			if (usesFlixelTex3Arg && !~/\bvec4\s+flixel_texture2D\s*\([^)]*,[^)]*,/.match(codeNC))
				headerInject.push('vec4 flixel_texture2D(sampler2D _b, vec2 _c, float _bias) { return flixel_texture2D(_b, _c); }');
			if (~/\bround\s*\(/.match(codeNC) && !~/\b(?:float|vec[234])\s+round\s*\(/.match(codeNC) && !~/#\s*define\s+round\b/.match(codeNC))
			{
				headerInject.push('float round(float x) { return floor(x + 0.5); }');
				headerInject.push('vec2 round(vec2 x) { return floor(x + 0.5); }');
				headerInject.push('vec3 round(vec3 x) { return floor(x + 0.5); }');
				headerInject.push('vec4 round(vec4 x) { return floor(x + 0.5); }');
			}
			if (~/\btrunc\s*\(/.match(codeNC) && !~/\b(?:float|vec[234])\s+trunc\s*\(/.match(codeNC) && !~/#\s*define\s+trunc\b/.match(codeNC))
			{
				headerInject.push('float trunc(float x) { return x < 0.0 ? ceil(x) : floor(x); }');
				headerInject.push('vec2 trunc(vec2 x) { return mix(ceil(x), floor(x), step(0.0, x)); }');
				headerInject.push('vec3 trunc(vec3 x) { return mix(ceil(x), floor(x), step(0.0, x)); }');
				headerInject.push('vec4 trunc(vec4 x) { return mix(ceil(x), floor(x), step(0.0, x)); }');
			}
			if (~/\bsinh\s*\(/.match(codeNC) && !~/\b(?:float|vec[234])\s+sinh\s*\(/.match(codeNC) && !~/#\s*define\s+sinh\b/.match(codeNC))
			{
				headerInject.push('float sinh(float x) { return (exp(x) - exp(-x)) * 0.5; }');
				headerInject.push('vec2 sinh(vec2 x) { return (exp(x) - exp(-x)) * 0.5; }');
				headerInject.push('vec3 sinh(vec3 x) { return (exp(x) - exp(-x)) * 0.5; }');
				headerInject.push('vec4 sinh(vec4 x) { return (exp(x) - exp(-x)) * 0.5; }');
			}
			if (~/\bcosh\s*\(/.match(codeNC) && !~/\b(?:float|vec[234])\s+cosh\s*\(/.match(codeNC) && !~/#\s*define\s+cosh\b/.match(codeNC))
			{
				headerInject.push('float cosh(float x) { return (exp(x) + exp(-x)) * 0.5; }');
				headerInject.push('vec2 cosh(vec2 x) { return (exp(x) + exp(-x)) * 0.5; }');
				headerInject.push('vec3 cosh(vec3 x) { return (exp(x) + exp(-x)) * 0.5; }');
				headerInject.push('vec4 cosh(vec4 x) { return (exp(x) + exp(-x)) * 0.5; }');
			}
			if (~/\btanh\s*\(/.match(codeNC) && !~/\b(?:float|vec[234])\s+tanh\s*\(/.match(codeNC) && !~/#\s*define\s+tanh\b/.match(codeNC))
			{
				headerInject.push('float tanh(float x) { float c = clamp(x, -10.0, 10.0); float e2 = exp(2.0 * c); return (e2 - 1.0) / (e2 + 1.0); }');
				headerInject.push('vec2 tanh(vec2 x) { vec2 c = clamp(x, -10.0, 10.0); vec2 e2 = exp(2.0 * c); return (e2 - 1.0) / (e2 + 1.0); }');
				headerInject.push('vec3 tanh(vec3 x) { vec3 c = clamp(x, -10.0, 10.0); vec3 e2 = exp(2.0 * c); return (e2 - 1.0) / (e2 + 1.0); }');
				headerInject.push('vec4 tanh(vec4 x) { vec4 c = clamp(x, -10.0, 10.0); vec4 e2 = exp(2.0 * c); return (e2 - 1.0) / (e2 + 1.0); }');
			}
			if (~/\biResolution\b/.match(codeNC) && !~/(?:#\s*define\s+iResolution\b|\b(?:uniform\s+)?vec[23]\s+iResolution\b)/.match(codeNC))
				headerInject.push('#define iResolution vec3(openfl_TextureSize, 1.0)');
			if (~/\biChannel0\b/.match(codeNC) && !~/(?:#\s*define\s+iChannel0\b|\buniform\s+sampler2D\s+iChannel0\b)/.match(codeNC))
				headerInject.push('#define iChannel0 bitmap');
			if ((codeNC.indexOf('getCamPos') >= 0 || codeNC.indexOf('textureCam') >= 0 || codeNC.indexOf('camToOg') >= 0)
				&& !~/\bvec2\s+getCamPos\s*\(/.match(codeNC))
			{
				headerInject.push('vec2 camToOg(vec2 pos) { return pos; }');
				headerInject.push('vec2 getCamPos(vec2 pos) { return pos; }');
				headerInject.push('vec4 textureCam(sampler2D b, vec2 pos) { return flixel_texture2D(b, camToOg(pos)); }');
			}
			if (~/\biTime\b/.match(codeNC) && !~/(?:#\s*define\s+iTime\b|\buniform\s+float\s+iTime\b)/.match(codeNC))
				headerInject.push('uniform float iTime;');
			if (~/\bfragColor\b/.match(codeNC) && !mainImgHasArgs && !~/#\s*define\s+fragColor\b/.match(codeNC))
				headerInject.push('#define fragColor gl_FragColor');

			if (headerInject.length > 0)
			{
				var phRe = ~/^([ \t]*#\s*pragma\s+header[^\n]*)/m;
				if (phRe.match(result))
				{
					var extra = headerInject.filter(s -> s != '#pragma header');
					if (extra.length > 0)
					{
						var mp = phRe.matchedPos();
						var endPos = mp.pos + mp.len;
						result = result.substr(0, endPos) + '\n' + extra.join('\n') + result.substr(endPos);
					}
				}
				else
				{
					result = headerInject.join('\n') + '\n' + result;
				}
			}
			else if (hasOpenflDecls && !~/\bprecision\s+(?:lowp|mediump|highp)\s+float\b/.match(codeNC))
			{
				result = '#ifdef GL_ES\nprecision mediump float;\n#endif\n' + result;
			}

			if (hasMainImg && !hasMain)
			{
				result += '\nvoid main() {\n    vec4 _stCol = flixel_texture2D(bitmap, openfl_TextureCoordv);\n    mainImage(_stCol, openfl_TextureCoordv * openfl_TextureSize);\n    gl_FragColor = _stCol;\n}\n';
			}
		}

		// inject hoisted global initializers at top of main
		if (initsForMain.length > 0)
		{
			var mainRe = ~/\bvoid\s+main\s*\(\s*(?:void\s*)?\)\s*\{/;
			var matched = mainRe.match(result);
			if (!matched && ~/#\s*define\s+mainImage\s+main\b/.match(result))
			{
				mainRe = ~/\bvoid\s+mainImage\s*\(\s*(?:void\s*)?\)\s*\{/;
				matched = mainRe.match(result);
			}
			if (matched)
			{
				var mp = mainRe.matchedPos();
				var insPos = mp.pos + mp.len;
				result = result.substr(0, insPos) + '\n    ' + initsForMain.join('\n    ') + '\n' + result.substr(insPos);
			}
		}

		// rename local variables that shadow GLSL built-in functions (e.g. float length = length(uv);
		// in MirrorRepeatWarpEffect.frag, which fails strict GLSL ES 1.00 compilation on Android GPUs)
		result = fixBuiltinNameShadowing(result);
		// lower GLSL 1.20+ local array initializers (`float a[3] = float[](...)` / `= { ... }`) to GLSL ES 1.00
		result = lowerLocalArrayInitializers(result);
		// type-aware int -> float coercion
		result = coerceGlslTypes(result, declTypes);
		// pass 3.5: fix common mod GLSL pixel-output bugs
		if (isFragment)
			result = applyModFragmentSafetyFixes(result);
		// inject _uWideX screen-space vignette / bars remapping when safe
		if (isFragment)
			result = applyWideHudOverlayRemap(result);
		// prevent 1px-thin discrete scanline shaders from aliasing/dropping lines when shader quality < 720p
		if (isFragment)
			result = applyScanlineDownscaleFix(result);
		// safe GLSL micro-optimizations (fast constant mod helper + overflow-safe GLES mediump)
		if (isFragment && allowMicroOpt)
			result = applyFragmentMicroOptimizations(result);
		return result;
	}

	static function lowerLocalArrayInitializers(src:String):String
	{
		if (src == null || src.length == 0 || src.indexOf('[') < 0 || src.indexOf('=') < 0)
			return src;

		var tokens = tokenize(src);
		var n = tokens.length;
		var out = new StringBuf();
		var i = 0;
		var braceDepth = 0;
		var parenDepth = 0;
		var atStmtStart = true;
		var changed = false;

		inline function isIgnorable(tk:GlslTok):Bool
			return tk.kind == TWS || tk.kind == TComment;

		inline function nextSig(idx:Int):Int
		{
			var k = idx;
			while (k < n && isIgnorable(tokens[k])) k++;
			return k;
		}

		while (i < n)
		{
			var tk = tokens[i];
			if (isIgnorable(tk) || tk.kind == TPP)
			{
				out.add(tk.val);
				i++;
				continue;
			}

			if (braceDepth >= 1 && parenDepth == 0 && atStmtStart && tk.kind == TID
				&& (DECL_TYPES.exists(tk.val) || tk.val == 'const' || tk.val == 'lowp' || tk.val == 'mediump' || tk.val == 'highp'))
			{
				var j = i;
				var prec:String = '';
				while (j < n)
				{
					var jt = tokens[j];
					if (jt.kind == TID && (jt.val == 'const' || jt.val == 'lowp' || jt.val == 'mediump' || jt.val == 'highp'))
					{
						if (jt.val != 'const') prec = jt.val + ' ';
						j = nextSig(j + 1);
					}
					else break;
				}
				if (j < n && tokens[j].kind == TID && DECL_TYPES.exists(tokens[j].val))
				{
					var ty = tokens[j].val;
					var afterTy = nextSig(j + 1);
					var arrName:String = null;
					var sizeStr:String = '';
					var afterDecl = -1;

					// Case A: <type> <name>[<size?>] = ...
					if (afterTy < n && tokens[afterTy].kind == TID)
					{
						var nmIdx = afterTy;
						var lbIdx = nextSig(nmIdx + 1);
						if (lbIdx < n && tokens[lbIdx].kind == TPunct && tokens[lbIdx].val == '[')
						{
							var sbSize = new StringBuf();
							var k = lbIdx + 1;
							var db = 1;
							while (k < n && db > 0)
							{
								if (tokens[k].val == '[') db++;
								else if (tokens[k].val == ']') { db--; if (db == 0) break; }
								if (tokens[k].kind != TComment) sbSize.add(tokens[k].val);
								k++;
							}
							if (k < n && tokens[k].val == ']')
							{
								arrName = tokens[nmIdx].val;
								sizeStr = sbSize.toString().trim();
								afterDecl = nextSig(k + 1);
							}
						}
					}
					// Case B: <type>[<size?>] <name> = ...
					else if (afterTy < n && tokens[afterTy].kind == TPunct && tokens[afterTy].val == '[')
					{
						var sbSize = new StringBuf();
						var k = afterTy + 1;
						var db = 1;
						while (k < n && db > 0)
						{
							if (tokens[k].val == '[') db++;
							else if (tokens[k].val == ']') { db--; if (db == 0) break; }
							if (tokens[k].kind != TComment) sbSize.add(tokens[k].val);
							k++;
						}
						if (k < n && tokens[k].val == ']')
						{
							var nmIdx = nextSig(k + 1);
							if (nmIdx < n && tokens[nmIdx].kind == TID)
							{
								arrName = tokens[nmIdx].val;
								sizeStr = sbSize.toString().trim();
								afterDecl = nextSig(nmIdx + 1);
							}
						}
					}

					if (arrName != null && afterDecl >= 0 && afterDecl < n && tokens[afterDecl].kind == TOP && tokens[afterDecl].val == '=')
					{
						// Collect RHS tokens until top-level ';'
						var rhsStart = nextSig(afterDecl + 1);
						var k = rhsStart;
						var dp = 0; var db2 = 0; var dk = 0;
						var semiIdx = -1;
						while (k < n)
						{
							var t = tokens[k];
							if (t.kind == TPunct)
							{
								if (t.val == '(') dp++;
								else if (t.val == ')') dp--;
								else if (t.val == '[') db2++;
								else if (t.val == ']') db2--;
								else if (t.val == '{') dk++;
								else if (t.val == '}') dk--;
								else if (t.val == ';' && dp == 0 && db2 == 0 && dk == 0) { semiIdx = k; break; }
							}
							k++;
						}

						if (semiIdx > rhsStart)
						{
							var rhsSig:Array<GlslTok> = [];
							for (r in rhsStart...semiIdx)
								if (!isIgnorable(tokens[r])) rhsSig.push(tokens[r]);

							var innerStart = -1;
							var innerEnd = -1;
							if (rhsSig.length >= 2 && rhsSig[0].val == '{' && rhsSig[rhsSig.length - 1].val == '}')
							{
								innerStart = 1;
								innerEnd = rhsSig.length - 1;
							}
							else if (rhsSig.length >= 5 && rhsSig[0].kind == TID && rhsSig[0].val == ty
								&& rhsSig[1].val == '[' && rhsSig[rhsSig.length - 1].val == ')')
							{
								var rbi = 2;
								var rbDepth = 1;
								while (rbi < rhsSig.length && rbDepth > 0)
								{
									if (rhsSig[rbi].val == '[') rbDepth++;
									else if (rhsSig[rbi].val == ']') rbDepth--;
									rbi++;
								}
								if (rbDepth == 0 && rbi < rhsSig.length && rhsSig[rbi].val == '(')
								{
									innerStart = rbi + 1;
									innerEnd = rhsSig.length - 1;
								}
							}

							if (innerStart >= 0 && innerEnd > innerStart)
							{
								var elems:Array<String> = [];
								var cur = new StringBuf();
								var edp = 0; var edb = 0; var edk = 0;
								for (eIdx in innerStart...innerEnd)
								{
									var et = rhsSig[eIdx];
									if (et.val == '(') edp++;
									else if (et.val == ')') edp--;
									else if (et.val == '[') edb++;
									else if (et.val == ']') edb--;
									else if (et.val == '{') edk++;
									else if (et.val == '}') edk--;
									if (et.kind == TPunct && et.val == ',' && edp == 0 && edb == 0 && edk == 0)
									{
										var s = cur.toString().trim();
										if (s.length > 0) elems.push(s);
										cur = new StringBuf();
									}
									else
									{
										if (cur.length > 0) cur.add(' ');
										cur.add(et.val);
									}
								}
								var tail = cur.toString().trim();
								if (tail.length > 0) elems.push(tail);

								if (elems.length > 0)
								{
									var finalSize = sizeStr.length > 0 ? sizeStr : Std.string(elems.length);
									out.add('$prec$ty $arrName[$finalSize];');
									for (ePos in 0...elems.length)
										out.add('\n    $arrName[$ePos] = ${elems[ePos]};');
									changed = true;
									i = semiIdx + 1;
									atStmtStart = true;
									continue;
								}
							}
						}
					}
				}
			}

			out.add(tk.val);
			if (tk.kind == TPunct)
			{
				if (tk.val == '{') { braceDepth++; atStmtStart = true; }
				else if (tk.val == '}') { if (braceDepth > 0) braceDepth--; atStmtStart = true; }
				else if (tk.val == ';') { atStmtStart = true; }
				else if (tk.val == '(') { parenDepth++; atStmtStart = false; }
				else if (tk.val == ')') { if (parenDepth > 0) parenDepth--; atStmtStart = false; }
				else atStmtStart = false;
			}
			else
			{
				atStmtStart = false;
			}
			i++;
		}

		return changed ? out.toString() : src;
	}

	static function applyModFragmentSafetyFixes(src:String):String
	{
		if (src == null || src.length == 0) return src;
		var out:String = src;

		// self-shadowing uniform float power; + float power = power...;
		if (~/\buniform\s+(?:(?:lowp|mediump|highp)\s+)?float\s+power\b/.match(out))
		{
			var shadowRe = ~/\bfloat\s+power\s*=\s*power\b/;
			if (shadowRe.match(out))
			{
				var mp = shadowRe.matchedPos();
				var before = out.substr(0, mp.pos);
				var afterStart:Int = mp.pos + mp.len;
				var semiIdx:Int = out.indexOf(';', afterStart);
				if (semiIdx > afterStart)
				{
					var rhsTail = out.substr(afterStart, semiIdx - afterStart + 1);
					var rest = ~/\bpower\b/g.replace(out.substr(semiIdx + 1), '_uli_loc_power');
					out = before + 'float _uli_loc_power = power' + rhsTail + rest;
				}
			}
		}

		// uninitialized loop accumulators in starburst-style shaders
		if (out.indexOf('layercol +=') >= 0)
			out = ~/\bvec3\s+layercol\s*;/g.replace(out, 'vec3 layercol = vec3(0.0);');
		if (out.indexOf('c +=') >= 0)
			out = ~/\bfloat\s+c\s*,\s*sc\s*,\s*L\s*;/g.replace(out, 'float c = 0.0, sc = 0.0, L = 0.0;');

		// DirectionalBlurEffect hardcoded 0.019 alpha -> preserve source alpha
		if (out.indexOf('0.019') >= 0 && out.indexOf('return vec4(acc') >= 0)
		{
			var alphaExpr = (out.indexOf('sampler2D tex') >= 0 && out.indexOf('vec2 uv') >= 0)
				? 'flixel_texture2D(tex, uv).a'
				: '1.0';
			out = ~/return\s+vec4\s*\(\s*acc\s*,\s*0\.019\s*\)\s*;/g.replace(out, 'return vec4(acc, ' + alphaExpr + ');');
		}

		return out;
	}

	static final SHADOWABLE_BUILTINS:Map<String, Bool> = [
		'length' => true, 'distance' => true, 'dot' => true, 'cross' => true,
		'normalize' => true, 'reflect' => true, 'refract' => true, 'mix' => true,
		'step' => true, 'smoothstep' => true, 'clamp' => true, 'min' => true,
		'max' => true, 'abs' => true, 'sign' => true, 'floor' => true,
		'ceil' => true, 'fract' => true, 'mod' => true, 'sin' => true,
		'cos' => true, 'tan' => true, 'asin' => true, 'acos' => true,
		'atan' => true, 'pow' => true, 'exp' => true, 'log' => true,
		'sqrt' => true, 'inversesqrt' => true, 'radians' => true, 'degrees' => true
	];

	static function fixBuiltinNameShadowing(src:String):String
	{
		if (src == null || src.length == 0) return src;
		var tokens = tokenize(src);
		var sig = sigIndices(tokens);
		if (sig.length < 4) return src;

		var scopes:Array<Map<String, String>> = [];
		var parenDepth = 0;
		var changed = false;

		function lookupRename(name:String):String
		{
			var i:Int = scopes.length - 1;
			while (i >= 0)
			{
				var r = scopes[i].get(name);
				if (r != null) return r;
				i--;
			}
			return null;
		}

		var k = 0;
		while (k < sig.length)
		{
			var t = tokens[sig[k]];
			if (t.kind == TPunct)
			{
				if (t.val == '{')
				{
					scopes.push(new Map());
					k++;
					continue;
				}
				else if (t.val == '}')
				{
					if (scopes.length > 0) scopes.pop();
					k++;
					continue;
				}
				else if (t.val == '(')
				{
					parenDepth++;
					k++;
					continue;
				}
				else if (t.val == ')')
				{
					if (parenDepth > 0) parenDepth--;
					k++;
					continue;
				}
			}

			// detect local variable declaration inside a block: <type> <builtinName> (= |;)
			if (scopes.length > 0 && parenDepth == 0 && t.kind == TID && DECL_TYPES.exists(t.val) && k + 2 < sig.length)
			{
				var prevOk = (k == 0);
				if (!prevOk)
				{
					var pt = tokens[sig[k - 1]];
					prevOk = (pt.kind == TPunct && (pt.val == ';' || pt.val == '{' || pt.val == '}'))
						|| (pt.kind == TID && (pt.val == 'const' || pt.val == 'highp' || pt.val == 'mediump' || pt.val == 'lowp'));
				}
				var nameTok = tokens[sig[k + 1]];
				var afterTok = tokens[sig[k + 2]];
				if (prevOk && nameTok.kind == TID && SHADOWABLE_BUILTINS.exists(nameTok.val)
					&& ((afterTok.kind == TOP && afterTok.val == '=') || (afterTok.kind == TPunct && afterTok.val == ';')))
				{
					var origName:String = nameTok.val;
					var newName = '_uli_var_' + origName;
					nameTok.val = newName;
					scopes[scopes.length - 1].set(origName, newName);
					changed = true;
					k += 2;
					continue;
				}
			}

			// replace non-call, non-field references to shadowed variables in active scopes
			if (scopes.length > 0 && t.kind == TID)
			{
				var renamed = lookupRename(t.val);
				if (renamed != null)
				{
					var isMember = (k > 0 && tokens[sig[k - 1]].kind == TOP && tokens[sig[k - 1]].val == '.');
					var isCall = (k + 1 < sig.length && tokens[sig[k + 1]].kind == TPunct && tokens[sig[k + 1]].val == '(');
					if (!isMember && !isCall)
					{
						t.val = renamed;
						changed = true;
					}
				}
			}

			k++;
		}

		return changed ? joinAll(tokens) : src;
	}

	static function applyScanlineDownscaleFix(src:String):String
	{
		if (src == null || src.indexOf('floor') < 0 || src.indexOf('==') < 0)
			return src;
		var hasOpenflTexSize = (src.indexOf('openfl_TextureSize') >= 0 || ~/^[ \t]*#\s*pragma\s+header\b/m.match(src));
		if (!hasOpenflTexSize)
			return src;
		if (src.indexOf('720') < 0 && src.toLowerCase().indexOf('scanline') < 0 && src.indexOf('openfl_TextureCoordv') < 0)
			return src;

		var re = ~/\b(m|mod)\s*\(\s*floor\s*\(([^()]+)\)\s*,\s*([A-Za-z_][A-Za-z0-9_.]*|[0-9]+(?:\.[0-9]*)?)\s*\)\s*==\s*0(?:\.0*)?\b/g;
		if (!re.match(src))
			return src;

		return re.map(src, function(r:EReg):String
		{
			var fn:String = r.matched(1);
			var expr = r.matched(2).trim();
			var period = r.matched(3).trim();
			if (~/^\d+$/.match(period))
				period += '.0';
			return '($fn($expr, $period) < min(abs($period) * 0.5, max(1.0, 720.0 / max(1.0, openfl_TextureSize.y))))';
		});
	}

	static function applyFragmentMicroOptimizations(src:String):String
	{
		if (src == null || src.length == 0) return src;
		var out:String = src;
		var injectedHeaderLines:Array<String> = [];

		// replace mod(expr, positiveFloatConst) with single-evaluation overloaded reciprocal-floor helpers
		if (out.indexOf('mod') >= 0)
		{
			var constIdByKey:Map<String, {id:String, lit:String, inv:String}> = new Map();
			var constOrder:Array<{id:String, lit:String, inv:String}> = [];
			var modRe = ~/\bmod\s*\(/;
			var sb = new StringBuf();
			var cur = 0;
			var replacedAny = false;

			while (modRe.matchSub(out, cur))
			{
				var mp = modRe.matchedPos();
				if (isInsideComment(out, mp.pos))
				{
					sb.addSub(out, cur, (mp.pos + mp.len) - cur);
					cur = mp.pos + mp.len;
					continue;
				}
				var openIdx:Int = mp.pos + mp.len - 1;
				var closeIdx:Int = findMatchingParen(out, openIdx);
				if (closeIdx < 0)
				{
					sb.addSub(out, cur, (mp.pos + mp.len) - cur);
					cur = mp.pos + mp.len;
					continue;
				}
				var inner = out.substr(openIdx + 1, closeIdx - openIdx - 1);
				var args:Array<String> = splitTopLevelCommas(inner);
				if (args.length == 2)
				{
					var cRaw = args[1].trim();
					var numRe = ~/^(\d+\.\d*|\.\d+)$/;
					if (numRe.match(cRaw))
					{
						var cVal:Float = Std.parseFloat(cRaw);
						if (!Math.isNaN(cVal) && cVal > 0.0001 && cVal < 100000.0)
						{
							var cKey = Std.string(cVal);
							var entry = constIdByKey.get(cKey);
							if (entry == null)
							{
								var id = '_uli_mod_' + constOrder.length;
								var invVal = 1.0 / cVal;
								var invStr = Std.string(invVal);
								if (invStr.indexOf('.') < 0 && invStr.indexOf('e') < 0 && invStr.indexOf('E') < 0)
									invStr += '.0';
								var litStr:String = cRaw;
								if (litStr.endsWith('.')) litStr += '0';
								entry = {id: id, lit: litStr, inv: invStr};
								constIdByKey.set(cKey, entry);
								constOrder.push(entry);
							}
							sb.addSub(out, cur, mp.pos - cur);
							sb.add(entry.id);
							sb.add('(');
							sb.add(args[0].trim());
							sb.add(')');
							cur = closeIdx + 1;
							replacedAny = true;
							continue;
						}
					}
				}
				sb.addSub(out, cur, (mp.pos + mp.len) - cur);
				cur = mp.pos + mp.len;
			}
			if (replacedAny)
			{
				sb.addSub(out, cur, out.length - cur);
				out = sb.toString();
				for (e in constOrder)
				{
					injectedHeaderLines.push('float ${e.id}(float _x) { return _x - floor(_x * ${e.inv}) * ${e.lit}; }');
					injectedHeaderLines.push('vec2 ${e.id}(vec2 _x) { return _x - floor(_x * ${e.inv}) * ${e.lit}; }');
					injectedHeaderLines.push('vec3 ${e.id}(vec3 _x) { return _x - floor(_x * ${e.inv}) * ${e.lit}; }');
					injectedHeaderLines.push('vec4 ${e.id}(vec4 _x) { return _x - floor(_x * ${e.inv}) * ${e.lit}; }');
				}
			}
		}

		// overflow-safe GLES mediump promotion for shaders without large constants / hash noise
		var cleanNoComments:String = stripComments(out);
		var hasLargeConstOrNoise = ~/\b(?:permute|cnoise|snoise|pnoise|simplex|hash|rand|random)\b/i.match(cleanNoComments)
			|| ~/\b\d{3,}(?:\.\d*)?\b/.match(cleanNoComments);
		var hasExplicitPrec:Bool = ~/\bprecision\s+(?:lowp|mediump|highp)\s+float\b/.match(cleanNoComments);
		var hasPragmaHeaderNow:Bool = ~/^[ \t]*#\s*pragma\s+header\b/m.match(out);

		if (!hasLargeConstOrNoise && !hasExplicitPrec && hasPragmaHeaderNow)
		{
			// keep time uniforms explicitly highp so long songs never lose sub-frame smoothness in FP16
			out = ~/\buniform\s+float\s+(iTime|uTime|time|rTime|elapsed|curTime)\b/g.replace(out, 'uniform highp float $1');
			injectedHeaderLines.unshift('#ifdef GL_ES\nprecision mediump float;\n#endif');
		}

		if (injectedHeaderLines.length > 0)
		{
			var phRe = ~/^([ \t]*#\s*pragma\s+header[^\n]*)/m;
			if (phRe.match(out))
			{
				var mp = phRe.matchedPos();
				var endPos = mp.pos + mp.len;
				out = out.substr(0, endPos) + '\n' + injectedHeaderLines.join('\n') + out.substr(endPos);
			}
			else
			{
				var precRe = ~/^([ \t]*precision\s+(?:lowp|mediump|highp)\s+float\s*;[^\n]*)/m;
				if (precRe.match(out))
				{
					var mp = precRe.matchedPos();
					var endPos = mp.pos + mp.len;
					out = out.substr(0, endPos) + '\n' + injectedHeaderLines.join('\n') + out.substr(endPos);
				}
				else
				{
					out = injectedHeaderLines.join('\n') + '\n' + out;
				}
			}
		}

		return out;
	}

	static function guardTextureSizeAxis(tokens:Array<GlslTok>)
	{
		var sig = sigIndices(tokens);
		var k = 0;
		while (k + 2 < sig.length)
		{
			var t0 = tokens[sig[k]];
			var t1 = tokens[sig[k + 1]];
			var t2 = tokens[sig[k + 2]];
			if (t0.kind == TID && t0.val == 'openfl_TextureSize'
				&& t1.kind == TOP && t1.val == '.'
				&& t2.kind == TID && (t2.val == 'x' || t2.val == 'y'))
			{
				var alreadyGuarded = (k >= 4
					&& tokens[sig[k - 4]].kind == TID && tokens[sig[k - 4]].val == 'max'
					&& tokens[sig[k - 3]].kind == TPunct && tokens[sig[k - 3]].val == '('
					&& tokens[sig[k - 2]].kind == TFloat && tokens[sig[k - 2]].val == '1.0'
					&& tokens[sig[k - 1]].kind == TPunct && tokens[sig[k - 1]].val == ',');
				var isLValue = (k + 3 < sig.length && tokens[sig[k + 3]].kind == TOP
					&& (tokens[sig[k + 3]].val == '=' || tokens[sig[k + 3]].val == '+=' || tokens[sig[k + 3]].val == '-='
						|| tokens[sig[k + 3]].val == '*=' || tokens[sig[k + 3]].val == '/='
						|| tokens[sig[k + 3]].val == '++' || tokens[sig[k + 3]].val == '--'));
				if (!alreadyGuarded && !isLValue)
				{
					var axisVal = (t2.val == 'y') ? '720.0' : '1280.0';
					t0.val = 'max(' + axisVal + ', openfl_TextureSize';
					t2.val = t2.val + ')';
				}
				k += 3;
			}
			else
			{
				k++;
			}
		}
	}

	static function rewriteMat2Vec2(src:String):String
	{
		var sb = new StringBuf();
		var ctorRe = ~/\bmat2\s*\(/;
		var cur = 0;
		while (ctorRe.matchSub(src, cur))
		{
			var mp = ctorRe.matchedPos();
			if (isInsideComment(src, mp.pos))
			{
				sb.addSub(src, cur, (mp.pos + mp.len) - cur);
				cur = mp.pos + mp.len;
				continue;
			}
			var openIdx = mp.pos + mp.len - 1;
			var closeIdx = findMatchingParen(src, openIdx);
			if (closeIdx < 0)
			{
				sb.addSub(src, cur, (mp.pos + mp.len) - cur);
				cur = mp.pos + mp.len;
				continue;
			}
			var inner = src.substr(openIdx + 1, closeIdx - openIdx - 1);
			var args = splitTopLevelCommas(inner);
			var replaced:String = null;
			if (args.length == 2)
			{
				var v0 = extractVec2Args(args[0]);
				var v1 = extractVec2Args(args[1]);
				if (v0 != null && v1 != null)
					replaced = 'mat2(' + v0.concat(v1).join(', ') + ')';
			}
			if (replaced != null)
			{
				sb.addSub(src, cur, mp.pos - cur);
				sb.add(replaced);
				cur = closeIdx + 1;
			}
			else
			{
				sb.addSub(src, cur, (mp.pos + mp.len) - cur);
				cur = mp.pos + mp.len;
			}
		}
		sb.addSub(src, cur);
		return sb.toString();
	}

	static function isInsideComment(src:String, targetPos:Int):Bool
	{
		var i = 0;
		while (i < targetPos && i < src.length)
		{
			var c = src.charCodeAt(i);
			if (c == '/'.code && i + 1 < src.length)
			{
				var c2 = src.charCodeAt(i + 1);
				if (c2 == '/'.code)
				{
					var nl = src.indexOf('\n', i);
					if (nl == -1 || nl >= targetPos) return true;
					i = nl + 1;
					continue;
				}
				else if (c2 == '*'.code)
				{
					var endC = src.indexOf('*/', i + 2);
					if (endC == -1 || endC + 1 >= targetPos) return true;
					i = endC + 2;
					continue;
				}
			}
			i++;
		}
		return false;
	}

	static function findMatchingParen(s:String, openIdx:Int):Int
	{
		var depth = 0;
		var i = openIdx;
		while (i < s.length)
		{
			var c = s.charCodeAt(i);
			if (c == '('.code) depth++;
			else if (c == ')'.code)
			{
				depth--;
				if (depth == 0) return i;
			}
			i++;
		}
		return -1;
	}

	static function extractVec2Args(arg:String):Array<String>
	{
		var trimmed = arg.trim();
		var re = ~/^vec2\s*\(/;
		if (!re.match(trimmed))
			return null;
		var mp = re.matchedPos();
		var openIdx = mp.pos + mp.len - 1;
		var closeIdx = findMatchingParen(trimmed, openIdx);
		if (closeIdx != trimmed.length - 1)
			return null;
		var inner = trimmed.substr(openIdx + 1, closeIdx - openIdx - 1);
		var parts = splitTopLevelCommas(inner);
		if (parts.length == 1)
		{
			var p = parts[0].trim();
			return p.length > 0 ? [p, p] : null;
		}
		if (parts.length == 2)
			return [parts[0].trim(), parts[1].trim()];
		return null;
	}

	static function tokenize(src:String):Array<GlslTok>
	{
		var tokens:Array<GlslTok> = [];
		var i = 0;
		var n:Int = src.length;
		var floatRe = ~/^(?:(?:\d+\.\d*|\.\d+)(?:[eE][+-]?\d+)?[fF]?|\d+(?:[eE][+-]?\d+)[fF]?|\d+[fF])/;
		var intRe = ~/^(?:0[xX][0-9a-fA-F]+[uUlL]?|\d+[uUlL]?)/;

		while (i < n)
		{
			var c = src.charCodeAt(i);
			// line comment //
			if (c == '/'.code && i + 1 < n && src.charCodeAt(i + 1) == '/'.code)
			{
				var j = src.indexOf('\n', i);
				if (j == -1) j = n;
				tokens.push({kind: TComment, val: src.substr(i, j - i), trivia: ''});
				i = j;
			}
			// block comment /*... */
			else if (c == '/'.code && i + 1 < n && src.charCodeAt(i + 1) == '*'.code)
			{
				var j = src.indexOf('*/', i + 2);
				j = (j == -1) ? n : (j + 2);
				tokens.push({kind: TComment, val: src.substr(i, j - i), trivia: ''});
				i = j;
			}
			// preprocessor line at start of line
			else if (c == '#'.code && isLineStart(src, i, tokens))
			{
				var j = i;
				while (j < n)
				{
					var nl = src.indexOf('\n', j);
					if (nl == -1)
					{
						j = n;
						break;
					}
					if (nl > i && src.charCodeAt(nl - 1) == '\\'.code)
						j = nl + 1;
					else
					{
						j = nl;
						break;
					}
				}
				tokens.push({kind: TPP, val: src.substr(i, j - i), trivia: ''});
				i = j;
			}
			// whitespace
			else if (c == ' '.code || c == '\t'.code || c == '\r'.code || c == '\n'.code)
			{
				var j = i + 1;
				while (j < n)
				{
					var wc = src.charCodeAt(j);
					if (wc == ' '.code || wc == '\t'.code || wc == '\r'.code || wc == '\n'.code) j++;
					else break;
				}
				tokens.push({kind: TWS, val: src.substr(i, j - i), trivia: ''});
				i = j;
			}
			// identifier
			else if ((c >= 'a'.code && c <= 'z'.code) || (c >= 'A'.code && c <= 'Z'.code) || c == '_'.code)
			{
				var j = i + 1;
				while (j < n)
				{
					var ic = src.charCodeAt(j);
					if ((ic >= 'a'.code && ic <= 'z'.code) || (ic >= 'A'.code && ic <= 'Z'.code) || (ic >= '0'.code && ic <= '9'.code) || ic == '_'.code)
						j++;
					else
						break;
				}
				tokens.push({kind: TID, val: src.substr(i, j - i), trivia: ''});
				i = j;
			}
			// numbers
			else if ((c >= '0'.code && c <= '9'.code) || (c == '.'.code && i + 1 < n && src.charCodeAt(i + 1) >= '0'.code && src.charCodeAt(i + 1) <= '9'.code))
			{
				var sub = src.substr(i);
				if (floatRe.match(sub))
				{
					var raw = floatRe.matched(0);
					i += raw.length;
					var clean = raw;
					if (clean.endsWith('f') || clean.endsWith('F'))
						clean = clean.substr(0, clean.length - 1);
					if (clean.indexOf('.') < 0 && clean.indexOf('e') < 0 && clean.indexOf('E') < 0)
						clean += '.0';
					tokens.push({kind: TFloat, val: clean, trivia: ''});
				}
				else if (intRe.match(sub))
				{
					var raw = intRe.matched(0);
					i += raw.length;
					tokens.push({kind: TInt, val: raw, trivia: ''});
				}
				else
				{
					tokens.push({kind: TOther, val: src.charAt(i), trivia: ''});
					i++;
				}
			}
			// multi-char operators
			else if (i + 1 < n && isTwoCharOp(src.substr(i, 2)))
			{
				tokens.push({kind: TOP, val: src.substr(i, 2), trivia: ''});
				i += 2;
			}
			else if ('(){}[];,'.indexOf(src.charAt(i)) >= 0)
			{
				tokens.push({kind: TPunct, val: src.charAt(i), trivia: ''});
				i++;
			}
			else if ('?:+-*/%<>=!&|^~.'.indexOf(src.charAt(i)) >= 0)
			{
				tokens.push({kind: TOP, val: src.charAt(i), trivia: ''});
				i++;
			}
			else
			{
				tokens.push({kind: TOther, val: src.charAt(i), trivia: ''});
				i++;
			}
		}
		return tokens;
	}

	static inline function isLineStart(src:String, i:Int, tokens:Array<GlslTok>):Bool
	{
		if (i == 0 || src.charCodeAt(i - 1) == '\n'.code)
			return true;
		if (tokens.length > 0 && tokens[tokens.length - 1].kind == TWS)
			return tokens.length < 2 || tokens[tokens.length - 1].val.indexOf('\n') >= 0;
		return false;
	}

	static inline function isTwoCharOp(s:String):Bool
	{
		return switch (s)
		{
			case '<=', '>=', '==', '!=', '&&', '||', '+=', '-=', '*=', '/=', '++', '--', '<<', '>>': true;
			default: false;
		};
	}

	static function cleanPreprocessor(tokens:Array<GlslTok>):Array<GlslTok>
	{
		var out:Array<GlslTok> = [];
		var i = 0;
		var verRe = ~/^#\s*version\b/;
		var modPragRe = ~/^#\s*pragma\s+modifier(?:Uniforms|Functions)\b/;
		var pragSemiRe = ~/^#\s*pragma\s+(header|body)\s*;\s*$/;
		var pragRe = ~/^#\s*pragma\s+(header|body)\b/;
		var fSuffixRe = ~/(^|[^0-9a-zA-Z_.])(\d+\.\d*|\.\d+)([eE][+-]?\d+)?[fF]\b/g;
		var fIntSuffixRe = ~/(^|[^0-9a-zA-Z_.])(\d+)([eE][+-]?\d+)?[fF]\b/g;

		while (i < tokens.length)
		{
			var t = tokens[i];
			if (t.kind == TPP)
			{
				if (verRe.match(t.val) || modPragRe.match(t.val))
				{
					i++;
					continue;
				}
				if (pragSemiRe.match(t.val))
				{
					t.val = ~/\s*;\s*$/.replace(t.val, '');
					out.push(t);
					i++;
					continue;
				}
				if (pragRe.match(t.val))
				{
					out.push(t);
					var j = i + 1;
					while (j < tokens.length && (tokens[j].kind == TWS || tokens[j].kind == TComment))
					{
						out.push(tokens[j]);
						j++;
					}
					if (j < tokens.length && tokens[j].kind == TPunct && tokens[j].val == ';')
						j++;
					i = j;
					continue;
				}
				t.val = fSuffixRe.map(t.val, function(r) {
					var expPart = r.matched(3);
					if (expPart == null) expPart = '';
					return r.matched(1) + r.matched(2) + expPart;
				});
				t.val = fIntSuffixRe.map(t.val, function(r) {
					var expPart = r.matched(3);
					if (expPart == null) expPart = '';
					return r.matched(1) + r.matched(2) + '.0' + expPart;
				});
				out.push(t);
				i++;
				continue;
			}
			out.push(t);
			i++;
		}
		return out;
	}

	static function rewriteMat3x2(src:String):String
	{
		// identify mat3x2 variable names before renaming type
		var varRe = ~/\bmat3x2\s+([A-Za-z_]\w*)/g;
		var m32Vars:Array<String> = [];
		var pos = 0;
		while (varRe.matchSub(src, pos))
		{
			m32Vars.push(varRe.matched(1));
			var mp = varRe.matchedPos();
			pos = mp.pos + mp.len;
		}

		src = ~/\bmat3x2\s*\(\s*0(?:\.0)?\s*\)/g.replace(src, 'mat3(0.0)');

		// rewrite mat3x2(a, b, c) -> mat3(vec3(a, 0.0), vec3(b, 0.0), vec3(c, 0.0))
		var sb = new StringBuf();
		var ctorRe = ~/\bmat3x2\s*\(/;
		var cur = 0;
		while (ctorRe.matchSub(src, cur))
		{
			var mp = ctorRe.matchedPos();
			sb.addSub(src, cur, mp.pos - cur);
			var p = mp.pos + mp.len;
			var d = 1;
			var args:Array<String> = [];
			var argStart = p;
			while (p < src.length && d > 0)
			{
				var ch = src.charAt(p);
				if (ch == '(') d++;
				else if (ch == ')')
				{
					d--;
					if (d == 0)
					{
						args.push(src.substr(argStart, p - argStart).trim());
						p++;
						break;
					}
				}
				else if (ch == ',' && d == 1)
				{
					args.push(src.substr(argStart, p - argStart).trim());
					argStart = p + 1;
				}
				p++;
			}
			if (args.length == 3)
				sb.add('mat3(vec3(${args[0]}, 0.0), vec3(${args[1]}, 0.0), vec3(${args[2]}, 0.0))');
			else
				sb.add('mat3(' + args.join(', ') + ')');
			cur = p;
		}
		sb.addSub(src, cur);
		src = ~/\bmat3x2\b/g.replace(sb.toString(), 'mat3');

		for (vn in m32Vars)
		{
			var idxRe = new EReg('\\b' + EReg.escape(vn) + '\\s*\\[([^\\]]+)\\](?!\\s*\\.\\s*xy)', 'g');
			src = idxRe.replace(src, vn + '[$1].xy');
		}
		return src;
	}

	static function rewriteTopLevelDecls(tokens:Array<GlslTok>, codeNC:String, declTypes:Map<String, String>, initsForMain:Array<String>):Array<GlslTok>
	{
		var outToks:Array<GlslTok> = [];
		var depth = 0;
		var parenDepth = 0;
		var inInitializer = false;
		var initBraceDepth = 0;
		var stmtStart = 0;

		var i = 0;
		while (i < tokens.length)
		{
			var t = tokens[i];
			if (depth == 0 && initBraceDepth == 0 && t.kind == TPP)
			{
				if (stmtStart < i)
					processTopLevelStmt(tokens.slice(stmtStart, i), codeNC, declTypes, initsForMain, outToks);
				outToks.push(t);
				stmtStart = i + 1;
				inInitializer = false;
				i++;
				continue;
			}
			if (t.kind == TOP && t.val == '=' && depth == 0)
			{
				inInitializer = true;
			}
			else if (t.kind == TPunct)
			{
				if (t.val == '(') parenDepth++;
				else if (t.val == ')') parenDepth = parenDepth > 0 ? parenDepth - 1 : 0;
				else if (t.val == '{')
				{
					if (depth == 0 && (inInitializer || initBraceDepth > 0))
						initBraceDepth++;
					else
					{
						if (depth == 0)
						{
							for (k in stmtStart...(i + 1)) outToks.push(tokens[k]);
							stmtStart = i + 1;
						}
						depth++;
					}
				}
				else if (t.val == '}')
				{
					if (initBraceDepth > 0)
						initBraceDepth--;
					else
					{
						depth = depth > 0 ? depth - 1 : 0;
						if (depth == 0)
						{
							for (k in stmtStart...(i + 1)) outToks.push(tokens[k]);
							stmtStart = i + 1;
						}
					}
				}
				else if (t.val == ';' && depth == 0 && parenDepth == 0 && initBraceDepth == 0)
				{
					inInitializer = false;
					var stmt = tokens.slice(stmtStart, i + 1);
					var sigS = stmt.filter(tk -> tk.kind != TWS && tk.kind != TComment && tk.kind != TPP);
					if (sigS.length == 1 && sigS[0].kind == TPunct && sigS[0].val == ';')
					{
						// keep ';' only if ending a struct definition
						var lookStart = outToks.length > 80 ? outToks.length - 80 : 0;
						var sb = new StringBuf();
						for (k in lookStart...outToks.length)
							if (outToks[k].kind != TComment) sb.add(outToks[k].val);
						if (~/\bstruct\s+\w*\s*\{[^}]*\}\s*$/.match(sb.toString()))
							for (tk in stmt) outToks.push(tk);
					}
					else
					{
						processTopLevelStmt(stmt, codeNC, declTypes, initsForMain, outToks);
					}
					stmtStart = i + 1;
				}
			}
			i++;
		}
		if (stmtStart < tokens.length)
			for (k in stmtStart...tokens.length) outToks.push(tokens[k]);

		return outToks;
	}

	static function processTopLevelStmt(stmt:Array<GlslTok>, codeNC:String, declTypes:Map<String, String>, initsForMain:Array<String>, outToks:Array<GlslTok>)
	{
		var sig:Array<Int> = [];
		for (idx in 0...stmt.length)
		{
			var tk = stmt[idx];
			if (tk.kind != TWS && tk.kind != TComment && tk.kind != TPP)
				sig.push(idx);
		}
		if (sig.length == 0)
		{
			for (tk in stmt) outToks.push(tk);
			return;
		}
		if (sig.length == 1 && stmt[sig[0]].kind == TPunct && stmt[sig[0]].val == ';')
			return;

		var first = stmt[sig[0]].val;
		var isUniform = first == 'uniform';
		var isConst = first == 'const';
		var isVarying = first == 'varying';
		var isAttribute = first == 'attribute';
		var idx0 = (isUniform || isConst || isVarying || isAttribute) ? 1 : 0;
		if (idx0 < sig.length && (stmt[sig[idx0]].val == 'lowp' || stmt[sig[idx0]].val == 'mediump' || stmt[sig[idx0]].val == 'highp'))
			idx0++;
		if (idx0 >= sig.length)
		{
			for (tk in stmt) outToks.push(tk);
			return;
		}

		var ty = stmt[sig[idx0]].val;
		if (!DECL_TYPES.exists(ty) || stmt[sig[sig.length - 1]].val != ';')
		{
			for (tk in stmt) outToks.push(tk);
			return;
		}
		if (idx0 + 2 < sig.length && stmt[sig[idx0 + 2]].kind == TPunct && stmt[sig[idx0 + 2]].val == '(')
		{
			for (tk in stmt) outToks.push(tk);
			return;
		}

		var typePos = sig[idx0];
		var semiPos = sig[sig.length - 1];
		var prefix = stmt.slice(0, typePos + 1);
		var rest = stmt.slice(typePos + 1, semiPos);
		var suffix = stmt.slice(semiPos);

		var decls:Array<Array<GlslTok>> = [];
		var curDecl:Array<GlslTok> = [];
		var dp = 0, db = 0, dk = 0;
		for (tk in rest)
		{
			if (tk.val == '(') dp++;
			else if (tk.val == ')') dp--;
			else if (tk.val == '[') db++;
			else if (tk.val == ']') db--;
			else if (tk.val == '{') dk++;
			else if (tk.val == '}') dk--;
			if (tk.kind == TPunct && tk.val == ',' && dp == 0 && db == 0 && dk == 0)
			{
				decls.push(curDecl);
				curDecl = [];
			}
			else
				curDecl.push(tk);
		}
		decls.push(curDecl);

		var rebuilt:Array<Array<GlslTok>> = [];
		var anyChanged = false;
		var dropConst = false;

		for (decl in decls)
		{
			var dsig:Array<Int> = [];
			for (idx in 0...decl.length)
				if (decl[idx].kind != TWS && decl[idx].kind != TComment) dsig.push(idx);
			if (dsig.length == 0) continue;

			var name = decl[dsig[0]].val;
			declTypes.set(name, ty);

			var eqPos = -1;
			dp = 0; db = 0; dk = 0;
			for (j in 0...decl.length)
			{
				var tk = decl[j];
				if (tk.val == '(') dp++;
				else if (tk.val == ')') dp--;
				else if (tk.val == '[') db++;
				else if (tk.val == ']') db--;
				else if (tk.val == '{') dk++;
				else if (tk.val == '}') dk--;
				else if (tk.kind == TOP && tk.val == '=' && dp == 0 && db == 0 && dk == 0)
				{
					eqPos = j;
					break;
				}
			}

			var lhs = eqPos >= 0 ? decl.slice(0, eqPos) : decl;
			var isArray = false;
			for (tk in lhs) if (tk.val == '[') { isArray = true; break; }

			if (eqPos >= 0)
			{
				while (lhs.length > 0 && lhs[lhs.length - 1].kind == TWS) lhs.pop();
				var rhs = decl.slice(eqPos + 1);
				var rhsSig = rhs.filter(tk -> tk.kind != TWS && tk.kind != TComment);

				if (isUniform)
				{
					anyChanged = true;
					rebuilt.push(lhs);
				}
				else if (isArray)
				{
					anyChanged = true;
					dropConst = true;
					rebuilt.push(lhs);

					var inner = rhsSig.copy();
					if (inner.length >= 2 && inner[0].val == '{' && inner[inner.length - 1].val == '}')
					{
						inner = inner.slice(1, inner.length - 1);
					}
					else
					{
						var lp = -1;
						for (k in 0...inner.length) if (inner[k].val == '(') { lp = k; break; }
						if (lp >= 0 && inner[inner.length - 1].val == ')')
							inner = inner.slice(lp + 1, inner.length - 1);
					}

					var elems:Array<Array<GlslTok>> = [];
					var curE:Array<GlslTok> = [];
					var dp2 = 0, db2 = 0, dk2 = 0;
					for (tk in inner)
					{
						if (tk.val == '(') dp2++;
						else if (tk.val == ')') dp2--;
						else if (tk.val == '[') db2++;
						else if (tk.val == ']') db2--;
						else if (tk.val == '{') dk2++;
						else if (tk.val == '}') dk2--;
						if (tk.kind == TPunct && tk.val == ',' && dp2 == 0 && db2 == 0 && dk2 == 0)
						{
							if (curE.length > 0) elems.push(curE);
							curE = [];
						}
						else
							curE.push(tk);
					}
					if (curE.length > 0) elems.push(curE);

					for (idxE in 0...elems.length)
					{
						var elStr = [for (x in elems[idxE]) x.val].join(' ');
						initsForMain.push('$name[$idxE] = $elStr;');
					}
				}
				else if (!isConst)
				{
					var sbRhs = new StringBuf();
					for (x in rhs) if (x.kind != TComment) sbRhs.add(x.val);
					var rhsStr = sbRhs.toString().trim();
					var isSimpleLit = ~/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$/.match(rhsStr);

					if (decls.length == 1 && ty == 'int' && isSimpleLit)
					{
						var modRe = new EReg('\\b' + EReg.escape(name) + '\\s*(?:\\+=|-=|\\*=|/=|=(?!=)|\\+\\+|--)', 'g');
						var modCount = 0;
						var mPos = 0;
						while (modRe.matchSub(codeNC, mPos))
						{
							modCount++;
							var mp = modRe.matchedPos();
							mPos = mp.pos + mp.len;
						}
						if (modCount <= 1)
						{
							anyChanged = true;
							var firstSig = 0;
							while (firstSig < prefix.length && (prefix[firstSig].kind == TWS || prefix[firstSig].kind == TComment || prefix[firstSig].kind == TPP))
								firstSig++;
							var newPrefix:Array<GlslTok> = [];
							for (k in 0...firstSig) newPrefix.push(prefix[k]);
							newPrefix.push({kind: TID, val: 'const', trivia: ''});
							newPrefix.push({kind: TWS, val: ' ', trivia: ''});
							for (k in firstSig...prefix.length)
								if (prefix[k].val != 'const') newPrefix.push(prefix[k]);
							prefix = newPrefix;
							rebuilt.push(decl);
							continue;
						}
					}

					anyChanged = true;
					dropConst = true;
					rebuilt.push(lhs);
					if (ty == 'float' && ~/^[+-]?\d+$/.match(rhsStr))
						rhsStr += '.0';
					initsForMain.push('$name = $rhsStr;');
				}
				else
				{
					rebuilt.push(decl);
				}
			}
			else
			{
				rebuilt.push(decl);
			}
		}

		if (!anyChanged)
		{
			for (tk in stmt) outToks.push(tk);
			return;
		}

		if (dropConst)
		{
			var cleaned:Array<GlslTok> = [];
			var skipSpace = false;
			for (tk in prefix)
			{
				if (tk.val == 'const')
				{
					skipSpace = true;
					continue;
				}
				if (skipSpace && tk.kind == TWS && tk.val.indexOf('\n') < 0)
				{
					skipSpace = false;
					continue;
				}
				skipSpace = false;
				cleaned.push(tk);
			}
			prefix = cleaned;
		}

		for (tk in prefix) outToks.push(tk);
		for (idx in 0...rebuilt.length)
		{
			if (idx > 0) outToks.push({kind: TPunct, val: ',', trivia: ''});
			for (tk in rebuilt[idx]) outToks.push(tk);
		}
		for (tk in suffix) outToks.push(tk);
	}

	static function coerceGlslTypes(src:String, globalTypes:Map<String, String>):String
	{
		var tokens = tokenize(src);
		var sigList:Array<GlslTok> = [];
		var triviaBuf = new StringBuf();
		var defineRe = ~/^#\s*define\s+([A-Za-z_]\w*)\s+(.+)$/;
		var intLitRe = ~/^[+-]?\d+$/;
		var floatLitRe = ~/^[+-]?(?:\d+\.\d*|\.\d+|\d+[eE][+-]?\d+)$/;
		var idOnlyRe = ~/^[A-Za-z_]\w*$/;
		var defineRaw:Map<String, String> = new Map();

		for (t in tokens)
		{
			if (t.kind == TWS || t.kind == TComment)
			{
				triviaBuf.add(t.val);
			}
			else if (t.kind == TPP)
			{
				if (defineRe.match(t.val))
				{
					var dn = defineRe.matched(1);
					var dv = defineRe.matched(2);
					dv = ~/\/\/.*$/.replace(dv, '');
					dv = ~/\/\*.*?\*\/\s*$/.replace(dv, '').trim();
					if (!globalTypes.exists(dn))
					{
						if (intLitRe.match(dv)) globalTypes.set(dn, 'int');
						else if (floatLitRe.match(dv)) globalTypes.set(dn, 'float');
					}
					if (idOnlyRe.match(dv))
						defineRaw.set(dn, dv);
				}
				sigList.push({kind: TPP, val: t.val, trivia: triviaBuf.toString()});
				triviaBuf = new StringBuf();
			}
			else
			{
				sigList.push({kind: t.kind, val: t.val, trivia: triviaBuf.toString()});
				triviaBuf = new StringBuf();
			}
		}
		var trailingTrivia = triviaBuf.toString();

		var types:Map<String, Bool> = new Map();
		for (k in BASE_TYPES.keys()) types.set(k, true);
		var structRe = ~/\bstruct\s+([A-Za-z_]\w*)\s*\{/g;
		var sPos = 0;
		while (structRe.matchSub(src, sPos))
		{
			types.set(structRe.matched(1), true);
			var mp = structRe.matchedPos();
			sPos = mp.pos + mp.len;
		}

		var typeAliases:Map<String, String> = new Map();
		inline function resolveTypeAlias(tyName:String):String
		{
			var cur = tyName;
			var hops = 0;
			while (typeAliases.exists(cur) && hops < 8)
			{
				cur = typeAliases.get(cur);
				hops++;
			}
			return cur;
		}
		for (_pass in 0...4)
		{
			for (dn => dv in defineRaw)
			{
				var resolved = resolveTypeAlias(dv);
				if (types.exists(resolved) && !types.exists(dn))
				{
					typeAliases.set(dn, resolved);
					types.set(dn, true);
				}
			}
		}

		var rootScope:Map<String, String> = [
			'openfl_TextureCoordv' => 'vec2',
			'openfl_TextureSize' => 'vec2',
			'openfl_Alphav' => 'float',
			'openfl_ColorMultiplierv' => 'vec4',
			'openfl_ColorOffsetv' => 'vec4',
			'openfl_HasColorTransform' => 'bool',
			'openfl_Position' => 'vec4',
			'openfl_TextureCoord' => 'vec2',
			'openfl_Alpha' => 'float',
			'openfl_ColorMultiplier' => 'vec4',
			'openfl_ColorOffset' => 'vec4',
			'openfl_Matrix' => 'mat4',
			'alpha' => 'float',
			'colorMultiplier' => 'vec4',
			'colorOffset' => 'vec4',
			'hasTransform' => 'bool',
			'hasColorTransform' => 'bool',
			'bitmap' => 'sampler',
			'openfl_Texture' => 'sampler',
			'gl_FragColor' => 'vec4',
			'gl_FragCoord' => 'vec4',
			'gl_Position' => 'vec4',
			'gl_PointCoord' => 'vec2',
			'iResolution' => 'vec3',
			'iTime' => 'float',
			'fragColor' => 'vec4'
		];
		for (k => v in globalTypes) rootScope.set(k, v);

		var scopes:Array<Map<String, String>> = [rootScope];
		var funcReturns:Map<String, String> = new Map();
		var funcSigs:Map<String, Array<Array<String>>> = new Map();
		var pos = 0;
		var n = sigList.length;
		var out = new StringBuf();
		var currentRet = 'unk';
		var eofTok:GlslTok = {kind: TEof, val: '', trivia: ''};

		inline function peek(off:Int = 0):GlslTok
			return (pos + off < n) ? sigList[pos + off] : eofTok;

		inline function consume():GlslTok
			return (pos < n) ? sigList[pos++] : eofTok;

		function lookup(name:String):String
		{
			var i = scopes.length - 1;
			while (i >= 0)
			{
				if (scopes[i].exists(name))
					return scopes[i].get(name);
				i--;
			}
			return 'unk';
		}

		function swizzleType(baseTy:String, field:String):String
		{
			var l = field.length;
			if (baseTy == 'vec2' || baseTy == 'vec3' || baseTy == 'vec4')
			{
				return switch (l) {
					case 1: 'float';
					case 2: 'vec2';
					case 3: 'vec3';
					case 4: 'vec4';
					default: 'unk';
				};
			}
			else if (baseTy == 'ivec2' || baseTy == 'ivec3' || baseTy == 'ivec4')
			{
				return switch (l) {
					case 1: 'int';
					case 2: 'ivec2';
					case 3: 'ivec3';
					case 4: 'ivec4';
					default: 'unk';
				};
			}
			return 'unk';
		}

		function coerceNodeFloat(node:ExprNode):ExprNode
		{
			if (node.ty != 'int')
				return node;
			if (node.isIntLit)
			{
				if (~/^\d+$/.match(node.text))
					return {text: node.text + '.0', ty: 'float', isIntLit: false};
				// preserve leading whitespace before digits e.g. ' 1' -> ' 1.0'
				var lm = ~/^(\s*-?\s*)(\d+)$/;
				if (lm.match(node.text))
					return {text: lm.matched(1) + lm.matched(2) + '.0', ty: 'float', isIntLit: false};
			}
			// preserve leading trivia outside float(...) call
			var tr = ~/^(\s*)(.*)$/s;
			if (tr.match(node.text))
				return {text: tr.matched(1) + 'float(' + tr.matched(2) + ')', ty: 'float', isIntLit: false};
			return {text: 'float(${node.text})', ty: 'float', isIntLit: false};
		}

		var parseExpr:Int->ExprNode = null;

		function parsePostfix():ExprNode
		{
			var tk = peek();
			var text:String;
			var ty:String;
			var isLit = false;

			if (tk.kind == TFloat)
			{
				consume();
				return {text: tk.trivia + tk.val, ty: 'float', isIntLit: false};
			}
			if (tk.kind == TInt)
			{
				consume();
				return {text: tk.trivia + tk.val, ty: 'int', isIntLit: true};
			}
			if (tk.kind == TPunct && tk.val == '(')
			{
				var lp = consume();
				var inner = parseExpr(0);
				var extra = new StringBuf();
				if (!(peek().kind == TPunct && peek().val == ')'))
				{
					var d = 0;
					while (pos < n && !(d == 0 && peek().kind == TPunct && peek().val == ')'))
					{
						var et = consume();
						if (et.kind == TPunct && et.val == '(') d++;
						else if (et.kind == TPunct && et.val == ')') d--;
						extra.add(et.trivia + et.val);
					}
				}
				var rp = (peek().kind == TPunct && peek().val == ')') ? consume() : {kind: TPunct, val: ')', trivia: ''};
				text = '${lp.trivia}(${inner.text}${extra.toString()}${rp.trivia})';
				ty = inner.ty;
			}
			else if (tk.kind == TID)
			{
				var idt = consume();
				var name = idt.val;
				if (peek().kind == TPunct && peek().val == '(')
				{
					var lp = consume();
					var args:Array<ExprNode> = [];
					var seps:Array<GlslTok> = [];
					var extraTail = new StringBuf();
					if (!(peek().kind == TPunct && peek().val == ')'))
					{
						while (pos < n)
						{
							args.push(parseExpr(1));
							if (peek().kind == TPunct && peek().val == ',')
								seps.push(consume());
							else
								break;
						}
						if (!(peek().kind == TPunct && peek().val == ')'))
						{
							var d = 0;
							while (pos < n && !(d == 0 && peek().kind == TPunct && peek().val == ')'))
							{
								var et = consume();
								if (et.kind == TPunct && et.val == '(') d++;
								else if (et.kind == TPunct && et.val == ')') d--;
								extraTail.add(et.trivia + et.val);
							}
						}
					}
					var rp = (peek().kind == TPunct && peek().val == ')') ? consume() : {kind: TPunct, val: ')', trivia: ''};

					if (FLOAT_ONLY_BUILTINS.exists(name) || name == 'clamp' || name == 'mix')
					{
						for (k in 0...args.length)
							if (args[k].ty == 'int') args[k] = coerceNodeFloat(args[k]);
					}
					else if (name == 'min' || name == 'max')
					{
						var hasFloat = false;
						for (a in args) if (FLOAT_LIKE.exists(a.ty)) { hasFloat = true; break; }
						if (hasFloat)
							for (k in 0...args.length)
								if (args[k].ty == 'int') args[k] = coerceNodeFloat(args[k]);
					}
					else if (funcSigs.exists(name))
					{
						var sigs = funcSigs.get(name);
						var matching:Array<Array<String>> = [];
						for (s in sigs)
							if (s.length == args.length)
								matching.push(s);
						if (matching.length > 0)
						{
							for (k in 0...args.length)
							{
								if (args[k].ty == 'int')
								{
									var allFloat = true;
									for (s in matching)
									{
										if (s[k] != 'float') { allFloat = false; break; }
									}
									if (allFloat)
										args[k] = coerceNodeFloat(args[k]);
								}
							}
						}
					}

					var resolvedCtor = resolveTypeAlias(name);
					if (types.exists(name) && resolvedCtor != 'void' && !resolvedCtor.startsWith('sampler'))
						ty = resolvedCtor;
					else if (name == 'flixel_texture2D' || name == 'texture2D' || name == 'texture2DProj' || name == 'texture2DLodEXT' || name == 'textureCube')
						ty = 'vec4';
					else if (name == 'length' || name == 'distance' || name == 'dot')
						ty = 'float';
					else if (name == 'cross')
						ty = 'vec3';
					else if (funcReturns.exists(name))
						ty = funcReturns.get(name);
					else if (FLOAT_ONLY_BUILTINS.exists(name) || name == 'abs' || name == 'sign' || name == 'min' || name == 'max' || name == 'mix' || name == 'clamp')
					{
						ty = args.length > 0 ? args[0].ty : 'float';
						if (ty == 'int' && name != 'abs' && name != 'sign' && name != 'min' && name != 'max')
							ty = 'float';
					}
					else
						ty = 'unk';

					var ab = new StringBuf();
					for (k in 0...args.length)
					{
						if (k > 0) { ab.add(seps[k - 1].trivia); ab.add(','); }
						ab.add(args[k].text);
					}
					text = '${idt.trivia}$name${lp.trivia}(${ab.toString()}${extraTail.toString()}${rp.trivia})';
				}
				else
				{
					text = idt.trivia + name;
					ty = lookup(name);
				}
			}
			else
			{
				var t = consume();
				return {text: t.trivia + t.val, ty: 'unk', isIntLit: false};
			}

			while (pos < n)
			{
				var ntk = peek();
				if (ntk.kind == TPunct && ntk.val == '[')
				{
					var lb = consume();
					var idxText:String = '';
					if (!(peek().kind == TPunct && peek().val == ']'))
						idxText = parseExpr(0).text;
					var rb = (peek().kind == TPunct && peek().val == ']') ? consume() : {kind: TPunct, val: ']', trivia: ''};
					text += '${lb.trivia}[${idxText}${rb.trivia}]';
					ty = switch (ty) {
						case 'vec2' | 'vec3' | 'vec4': 'float';
						case 'mat2': 'vec2';
						case 'mat3': 'vec3';
						case 'mat4': 'vec4';
						case 'ivec2' | 'ivec3' | 'ivec4': 'int';
						case 'bvec2' | 'bvec3' | 'bvec4': 'bool';
						case 'float' | 'int' | 'bool': ty;
						default: 'unk';
					};
					isLit = false;
				}
				else if (ntk.kind == TOP && ntk.val == '.')
				{
					var dot = consume();
					if (peek().kind == TID)
					{
						var fld = consume();
						text += '${dot.trivia}.${fld.val}';
						ty = swizzleType(ty, fld.val);
					}
					else
					{
						text += '${dot.trivia}.';
						ty = 'unk';
					}
					isLit = false;
				}
				else if (ntk.kind == TOP && (ntk.val == '++' || ntk.val == '--'))
				{
					var op = consume();
					text += op.trivia + op.val;
					isLit = false;
				}
				else
					break;
			}
			return {text: text, ty: ty, isIntLit: isLit};
		}

		function parseUnary():ExprNode
		{
			var tk = peek();
			if (tk.kind == TOP && (tk.val == '+' || tk.val == '-' || tk.val == '!' || tk.val == '~' || tk.val == '++' || tk.val == '--'))
			{
				consume();
				var inner = parseUnary();
				if (tk.val == '-' && inner.isIntLit && ~/^\s*\d+$/.match(inner.text))
					return {text: tk.trivia + tk.val + inner.text, ty: inner.ty, isIntLit: true};
				return {text: tk.trivia + tk.val + inner.text, ty: inner.ty, isIntLit: false};
			}
			return parsePostfix();
		}

		parseExpr = function(minPrec:Int):ExprNode
		{
			var node = parseUnary();
			while (pos < n)
			{
				var tk = peek();
				if (tk.kind != TOP && !(tk.kind == TPunct && tk.val == ','))
					break;
				var op = tk.val;
				if (!PRECS.exists(op) || PRECS.get(op) < minPrec)
					break;
				var prec = PRECS.get(op);
				var opTok = consume();

				if (op == '?')
				{
					var tNode = parseExpr(0);
					var colTok = (peek().kind == TOP && peek().val == ':') ? consume() : {kind: TOP, val: ':', trivia: ''};
					var fNode = parseExpr(2);
					if (FLOAT_LIKE.exists(tNode.ty) && fNode.ty == 'int')
						fNode = coerceNodeFloat(fNode);
					else if (FLOAT_LIKE.exists(fNode.ty) && tNode.ty == 'int')
						tNode = coerceNodeFloat(tNode);
					var resTy = tNode.ty != 'unk' ? tNode.ty : fNode.ty;
					node = {text: '${node.text}${opTok.trivia}?${tNode.text}${colTok.trivia}:${fNode.text}', ty: resTy, isIntLit: false};
					continue;
				}

				var isRight = (op == '=' || op == '+=' || op == '-=' || op == '*=' || op == '/=' || op == '?');
				var rNode = parseExpr(isRight ? prec : prec + 1);

				if (op == '=' || op == '+=' || op == '-=' || op == '*=' || op == '/=')
				{
					if (op == '=')
					{
						if (node.ty == 'float' && rNode.ty == 'int')
							rNode = coerceNodeFloat(rNode);
						else if (node.ty == 'vec4' && rNode.ty == 'vec3')
							rNode = {text: ' vec4(' + rNode.text.trim() + ', 1.0)', ty: 'vec4', isIntLit: false};
					}
					else
					{
						if (FLOAT_LIKE.exists(node.ty) && rNode.ty == 'int')
							rNode = coerceNodeFloat(rNode);
					}
					node = {text: '${node.text}${opTok.trivia}$op${rNode.text}', ty: node.ty, isIntLit: false};
				}
				else if (op == '+' || op == '-' || op == '*' || op == '/')
				{
					if (FLOAT_LIKE.exists(node.ty) && rNode.ty == 'int')
					{
						rNode = coerceNodeFloat(rNode);
					}
					else if (FLOAT_LIKE.exists(rNode.ty) && node.ty == 'int')
					{
						node = coerceNodeFloat(node);
						node.ty = rNode.ty;
					}
					else if (FLOAT_LIKE.exists(node.ty) && FLOAT_LIKE.exists(rNode.ty))
					{
						if (VEC_MAT_TYPES.exists(rNode.ty) && node.ty == 'float')
							node.ty = rNode.ty;
					}
					else if (node.ty == 'unk' && FLOAT_LIKE.exists(rNode.ty))
					{
						node.ty = rNode.ty;
					}
					node = {text: '${node.text}${opTok.trivia}$op${rNode.text}', ty: node.ty, isIntLit: false};
				}
				else if (op == '<' || op == '>' || op == '<=' || op == '>=' || op == '==' || op == '!=')
				{
					if (FLOAT_LIKE.exists(node.ty) && rNode.ty == 'int')
						rNode = coerceNodeFloat(rNode);
					else if (FLOAT_LIKE.exists(rNode.ty) && node.ty == 'int')
						node = coerceNodeFloat(node);
					node = {text: '${node.text}${opTok.trivia}$op${rNode.text}', ty: 'bool', isIntLit: false};
				}
				else if (op == ',')
				{
					node = {text: '${node.text}${opTok.trivia},${rNode.text}', ty: rNode.ty, isIntLit: false};
				}
				else
				{
					node = {text: '${node.text}${opTok.trivia}$op${rNode.text}', ty: (op == '&&' || op == '||') ? 'bool' : node.ty, isIntLit: false};
				}
			}
			return node;
		};

		inline function isDeclStart():Bool
		{
			var t = peek();
			return t.kind == TID && (QUALIFIERS.exists(t.val) || types.exists(t.val) || t.val == 'struct');
		}

		function parseDeclOrExprNoSemi()
		{
			if (isDeclStart())
			{
				while (peek().kind == TID && QUALIFIERS.exists(peek().val))
				{
					var q = consume();
					out.add(q.trivia + q.val);
				}
				if (peek().kind == TID && types.exists(peek().val))
				{
					var tyTok = consume();
					out.add(tyTok.trivia + tyTok.val);
					var baseTy = resolveTypeAlias(tyTok.val);
					while (pos < n && peek().kind == TID)
					{
						var nm = consume();
						out.add(nm.trivia + nm.val);
						scopes[scopes.length - 1].set(nm.val, baseTy);
						while (peek().kind == TPunct && peek().val == '[')
						{
							var lb = consume();
							out.add(lb.trivia + '[');
							if (!(peek().kind == TPunct && peek().val == ']'))
								out.add(parseExpr(1).text);
							var rb = (peek().kind == TPunct && peek().val == ']') ? consume() : {kind: TPunct, val: ']', trivia: ''};
							out.add(rb.trivia + ']');
						}
						if (peek().kind == TOP && peek().val == '=')
						{
							var eq = consume();
							out.add(eq.trivia + '=');
							var rhs = parseExpr(1);
							if (baseTy == 'float' && rhs.ty == 'int')
								rhs = coerceNodeFloat(rhs);
							out.add(rhs.text);
						}
						if (peek().kind == TPunct && peek().val == ',')
						{
							var cm = consume();
							out.add(cm.trivia + ',');
						}
						else
							break;
					}
					return;
				}
			}
			out.add(parseExpr(0).text);
		}

		var parseBlockOrStmt:Void->Void = null;

		function parseDeclOrExprStmt()
		{
			if (isDeclStart())
			{
				if (peek().val == 'struct')
				{
					while (pos < n && !(peek().kind == TPunct && peek().val == '{'))
					{
						var t = consume();
						out.add(t.trivia + t.val);
					}
					if (peek().kind == TPunct && peek().val == '{')
					{
						var lb = consume();
						out.add(lb.trivia + '{');
						var d = 1;
						while (pos < n && d > 0)
						{
							var t = consume();
							if (t.val == '{') d++;
							else if (t.val == '}') d--;
							out.add(t.trivia + t.val);
						}
						while (pos < n && !(peek().kind == TPunct && peek().val == ';'))
						{
							var t = consume();
							out.add(t.trivia + t.val);
						}
						if (peek().kind == TPunct && peek().val == ';')
						{
							var sc = consume();
							out.add(sc.trivia + ';');
						}
					}
					return;
				}

				while (peek().kind == TID && QUALIFIERS.exists(peek().val))
				{
					var q = consume();
					out.add(q.trivia + q.val);
				}
				if (peek().kind == TID && types.exists(peek().val))
				{
					var tyTok = consume();
					out.add(tyTok.trivia + tyTok.val);
					var baseTy = resolveTypeAlias(tyTok.val);

					// function declaration / definition
					if (peek(0).kind == TID && peek(1).kind == TPunct && peek(1).val == '(')
					{
						var fnTok = consume();
						out.add(fnTok.trivia + fnTok.val);
						funcReturns.set(fnTok.val, baseTy);
						var lp = consume();
						out.add(lp.trivia + '(');
						var pScope:Map<String, String> = new Map();
						var paramTypes:Array<String> = [];

						while (pos < n && !(peek().kind == TPunct && peek().val == ')'))
						{
							var pTy = 'unk';
							while (peek().kind == TID && QUALIFIERS.exists(peek().val))
							{
								var qt = consume();
								out.add(qt.trivia + qt.val);
							}
							if (peek().kind == TID && types.exists(peek().val))
							{
								var pt = consume();
								out.add(pt.trivia + pt.val);
								pTy = resolveTypeAlias(pt.val);
							}
							if (peek().kind == TID)
							{
								var pn = consume();
								out.add(pn.trivia + pn.val);
								pScope.set(pn.val, pTy);
							}
							paramTypes.push(pTy);
							while (peek().kind == TPunct && peek().val == '[')
							{
								var lb = consume();
								out.add(lb.trivia + '[');
								while (pos < n && !(peek().kind == TPunct && peek().val == ']'))
								{
									var t = consume();
									out.add(t.trivia + t.val);
								}
								if (peek().kind == TPunct && peek().val == ']')
								{
									var rb = consume();
									out.add(rb.trivia + ']');
								}
							}
							if (peek().kind == TPunct && peek().val == ',')
							{
								var cm = consume();
								out.add(cm.trivia + ',');
							}
							else if (!(peek().kind == TPunct && peek().val == ')'))
							{
								var t = consume();
								out.add(t.trivia + t.val);
							}
						}
						if (paramTypes.length == 1 && paramTypes[0] == 'void')
							paramTypes = [];
						var sigListForFn = funcSigs.get(fnTok.val);
						if (sigListForFn == null)
						{
							sigListForFn = [];
							funcSigs.set(fnTok.val, sigListForFn);
						}
						sigListForFn.push(paramTypes);
						if (peek().kind == TPunct && peek().val == ')')
						{
							var rp = consume();
							out.add(rp.trivia + ')');
						}
						if (peek().kind == TPunct && peek().val == ';')
						{
							var sc = consume();
							out.add(sc.trivia + ';');
							return;
						}
						if (peek().kind == TPunct && peek().val == '{')
						{
							var prevRet = currentRet;
							currentRet = baseTy;
							scopes.push(pScope);
							parseBlockOrStmt();
							scopes.pop();
							currentRet = prevRet;
							return;
						}
					}

					// variable declarations
					while (pos < n && peek().kind == TID)
					{
						var nm = consume();
						out.add(nm.trivia + nm.val);
						scopes[scopes.length - 1].set(nm.val, baseTy);
						while (peek().kind == TPunct && peek().val == '[')
						{
							var lb = consume();
							out.add(lb.trivia + '[');
							if (!(peek().kind == TPunct && peek().val == ']'))
								out.add(parseExpr(1).text);
							var rb = (peek().kind == TPunct && peek().val == ']') ? consume() : {kind: TPunct, val: ']', trivia: ''};
							out.add(rb.trivia + ']');
						}
						if (peek().kind == TOP && peek().val == '=')
						{
							var eq = consume();
							out.add(eq.trivia + '=');
							if (peek().kind == TPunct && peek().val == '{')
							{
								var d = 0;
								while (pos < n)
								{
									var t = consume();
									out.add(t.trivia + t.val);
									if (t.val == '{') d++;
									else if (t.val == '}') { d--; if (d == 0) break; }
								}
							}
							else
							{
								var rhs = parseExpr(1);
								if (baseTy == 'float' && rhs.ty == 'int')
									rhs = coerceNodeFloat(rhs);
								out.add(rhs.text);
							}
						}
						if (peek().kind == TPunct && peek().val == ',')
						{
							var cm = consume();
							out.add(cm.trivia + ',');
						}
						else
							break;
					}
					if (peek().kind == TPunct && peek().val == ';')
					{
						var sc = consume();
						out.add(sc.trivia + ';');
					}
					return;
				}
			}

			if (scopes.length == 1 && peek(0).kind == TID && peek(1).kind == TID && peek(2).kind == TPunct && peek(2).val == '('
				&& peek(0).val != 'return' && peek(0).val != 'else' && peek(0).val != 'case')
			{
				var la = 3;
				var dpLa = 1;
				while (pos + la < n && dpLa > 0)
				{
					var lt = peek(la);
					if (lt.kind == TPunct && lt.val == '(') dpLa++;
					else if (lt.kind == TPunct && lt.val == ')') dpLa--;
					la++;
				}
				var afterParen = peek(la);
				if (dpLa == 0 && afterParen.kind == TPunct && (afterParen.val == '{' || afterParen.val == ';'))
				{
					var rtTok = consume();
					var fnTok = consume();
					var lp = consume();
					out.add(rtTok.trivia + rtTok.val + fnTok.trivia + fnTok.val + lp.trivia + '(');
					var pScope:Map<String, String> = new Map();
					var pTy = 'unk';
					while (pos < n && !(peek().kind == TPunct && peek().val == ')'))
					{
						var t = consume();
						out.add(t.trivia + t.val);
						if (t.kind == TID && types.exists(t.val))
							pTy = resolveTypeAlias(t.val);
						else if (t.kind == TID && !QUALIFIERS.exists(t.val))
						{
							pScope.set(t.val, pTy);
							pTy = 'unk';
						}
						else if (t.kind == TPunct && t.val == ',')
							pTy = 'unk';
					}
					if (peek().kind == TPunct && peek().val == ')')
					{
						var rp = consume();
						out.add(rp.trivia + ')');
					}
					if (peek().kind == TPunct && peek().val == ';')
					{
						var sc = consume();
						out.add(sc.trivia + ';');
						return;
					}
					if (peek().kind == TPunct && peek().val == '{')
					{
						var prevRet = currentRet;
						currentRet = 'unk';
						scopes.push(pScope);
						parseBlockOrStmt();
						scopes.pop();
						currentRet = prevRet;
						return;
					}
				}
			}

			if (pos < n)
			{
				var before = pos;
				out.add(parseExpr(0).text);
				if (peek().kind == TPunct && peek().val == ';')
				{
					var sc = consume();
					out.add(sc.trivia + ';');
				}
				else if (pos == before)
				{
					var t = consume();
					out.add(t.trivia + t.val);
				}
			}
		}

		parseBlockOrStmt = function():Void
		{
			var tk = peek();
			if (tk.kind == TEof) return;
			if (tk.kind == TPP)
			{
				out.add(tk.trivia + tk.val);
				consume();
				return;
			}
			if (tk.kind == TPunct && tk.val == ';')
			{
				out.add(tk.trivia + ';');
				consume();
				return;
			}
			if (tk.kind == TPunct && tk.val == '{')
			{
				var lb = consume();
				out.add(lb.trivia + '{');
				scopes.push(new Map());
				while (pos < n && !(peek().kind == TPunct && peek().val == '}'))
					parseBlockOrStmt();
				if (peek().kind == TPunct && peek().val == '}')
				{
					var rb = consume();
					out.add(rb.trivia + '}');
				}
				scopes.pop();
				return;
			}
			if (tk.kind == TID && tk.val == 'if')
			{
				var kw = consume(); out.add(kw.trivia + 'if');
				var lp = consume(); out.add(lp.trivia + lp.val);
				out.add(parseExpr(0).text);
				if (peek().kind == TPunct && peek().val == ')')
				{
					var rp = consume(); out.add(rp.trivia + ')');
				}
				parseBlockOrStmt();
				if (peek().kind == TID && peek().val == 'else')
				{
					var el = consume(); out.add(el.trivia + 'else');
					parseBlockOrStmt();
				}
				return;
			}
			if (tk.kind == TID && (tk.val == 'while' || tk.val == 'for'))
			{
				var kw = consume(); out.add(kw.trivia + kw.val);
				scopes.push(new Map());
				var lp = consume(); out.add(lp.trivia + lp.val);
				if (kw.val == 'for')
				{
					if (!(peek().kind == TPunct && peek().val == ';'))
						parseDeclOrExprNoSemi();
					if (peek().kind == TPunct && peek().val == ';')
					{
						var sc1 = consume(); out.add(sc1.trivia + ';');
					}
					if (!(peek().kind == TPunct && peek().val == ';'))
						out.add(parseExpr(0).text);
					if (peek().kind == TPunct && peek().val == ';')
					{
						var sc2 = consume(); out.add(sc2.trivia + ';');
					}
					if (!(peek().kind == TPunct && peek().val == ')'))
						out.add(parseExpr(0).text);
				}
				else
				{
					out.add(parseExpr(0).text);
				}
				if (peek().kind == TPunct && peek().val == ')')
				{
					var rp = consume(); out.add(rp.trivia + ')');
				}
				parseBlockOrStmt();
				scopes.pop();
				return;
			}
			if (tk.kind == TID && tk.val == 'return')
			{
				var kw = consume(); out.add(kw.trivia + 'return');
				if (!(peek().kind == TPunct && peek().val == ';'))
				{
					var val = parseExpr(0);
					if (currentRet == 'float' && val.ty == 'int')
						val = coerceNodeFloat(val);
					out.add(val.text);
				}
				if (peek().kind == TPunct && peek().val == ';')
				{
					var sc = consume(); out.add(sc.trivia + ';');
				}
				return;
			}
			if (tk.kind == TID && (tk.val == 'break' || tk.val == 'continue' || tk.val == 'discard'))
			{
				var kw = consume(); out.add(kw.trivia + kw.val);
				if (peek().kind == TPunct && peek().val == ';')
				{
					var sc = consume(); out.add(sc.trivia + ';');
				}
				return;
			}
			parseDeclOrExprStmt();
		};

		while (pos < n)
			parseBlockOrStmt();
		out.add(trailingTrivia);
		return out.toString();
	}

	static function stripComments(s:String):String
	{
		var out = new StringBuf();
		var i = 0;
		var n = s.length;
		while (i < n)
		{
			var c = s.charCodeAt(i);
			if (c == '/'.code && i + 1 < n && s.charCodeAt(i + 1) == '/'.code)
			{
				var j = s.indexOf('\n', i);
				if (j == -1) break;
				out.add('\n');
				i = j + 1;
			}
			else if (c == '/'.code && i + 1 < n && s.charCodeAt(i + 1) == '*'.code)
			{
				var j = s.indexOf('*/', i + 2);
				i = (j == -1) ? n : (j + 2);
				out.add(' ');
			}
			else
			{
				out.addChar(c);
				i++;
			}
		}
		return out.toString();
	}

	static function sigIndices(tokens:Array<GlslTok>):Array<Int>
	{
		var res:Array<Int> = [];
		for (i in 0...tokens.length)
			if (tokens[i].kind != TWS && tokens[i].kind != TComment) res.push(i);
		return res;
	}

	static function joinNonComments(tokens:Array<GlslTok>):String
	{
		var sb = new StringBuf();
		for (t in tokens) if (t.kind != TComment) sb.add(t.val);
		return sb.toString();
	}

	static function joinAll(tokens:Array<GlslTok>):String
	{
		var sb = new StringBuf();
		for (t in tokens) sb.add(t.val);
		return sb.toString();
	}
}
