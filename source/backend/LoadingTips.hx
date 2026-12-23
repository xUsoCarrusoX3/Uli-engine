package backend;

import flixel.FlxG;

class LoadingTips
{
	static final CURATED_TIPS:Array<String> = [
		"BF really said 'beep boop' and somehow won a rap battle against a demon.",
		"Ftbb was the first V-slice mod compatible with Uli Engine.",
		"No thoughts, just 4 arrows and questionable posture.",
		"If you miss on the easiest part, pretend it was a lag spike. We won't snitch.",
		"Ghost tapping is on, so technically you didn't miss — you just freestyled.",
		"Your keyboard is fighting for its life right now.",
		"Lowkey convinced Boyfriend only knows 4 vowels and a dream.",
		"Remember: blinking during a 240 BPM jack stream is a skill issue.",
		"Hydration check: sip some water before your fingers lock up.",
		"If your friend picks a modchart song without warning you, that's legally betrayal.",
		"Online Multiplayer tip: the Host can disable modcharts if someone gets too toxic.",
		"Holding down-scroll doesn't make you weird, it just means you came from osu!mania.",
		"Pico brought an Uzi to a rap battle and still respected the 4-beat countdown.",
		"Girlfriend has been sitting on those speakers since 2020 with zero back support.",
		"Bro really thought he was getting an FC until that one stray note at 98%.",
		"Pro tip: staring at the loading bar makes it load 0% faster, statistically.",
		"When the song hits 300 BPM and your fingers start speaking Morse code.",
		"Don't panic if your phone gets warm — that's just shaders cooking.",
		"Friendly reminder: Optimize Mods shrinks 2 GB mods without nuking your sprites.",
		"You don't need 999 FPS to hit a Sick, you just need to stop mashing.",
		"BF facing an interdimensional deity: 'skdoo bep'.",
		"If the chart looks unreadable, squint harder or blame the charter.",
		"Shoutout to everyone hitting 100% accuracy on a cracked phone screen.",
		"Wait, you actually read these loading tips? Respect.",
		"Your opponent in Online is already warming up their fingers. Lock in.",
		"That one sustain note you let go 2ms too early? Yeah, it still hurts.",
		"Daddy Dearest really hired an entire army instead of just saying 'no'.",
		"When the instrumental slaps so hard you forget to actually press the notes.",
		"Playing with sound off is basically rhythm gaming on nightmare difficulty.",
		"Plot twist: the real final boss was the audio offset all along.",
		"Check your battery before starting a 12-minute marathon song.",
		"If you lose in multiplayer, blame ping. Even if your ping is 14ms.",
		"Two thumbs on mobile vs a mechanical keyboard on PC — respect the grind.",
		"Pressing space to dodge in Indie Cross is basically a full-time cardio workout.",
		"That 'Good' rating ruining an all-Sick combo hits different.",
		"Remember when Ballistic felt impossible? Look at you now.",
		"POV: you're about to miss the very last note of the song.",
		"Some people go to the gym; FNF players do 16th-note stairs.",
		"Your wrists called — they're requesting a 30-second stretch break.",
		"Unpopular opinion: Tutorial on Nightmare is secretly harder than Week 1.",
		"If a mod has 47 Lua scripts, Async Preload is doing the heavy lifting right now.",
		"Switching sides in Online lets you finally play as the boss character.",
		"No-Fail mode is on? Good, now you can survive the spam with dignity.",
		"Fun fact: Boyfriend canonically doesn't fear gods, only lightning.",
		"Never trust a calm piano intro in an FNF mod. Ever.",
		"If the screen suddenly turns 4:3, something chaotic is about to happen.",
		"Your spacebar is trembling in anticipation.",
		"When the BPM doubles mid-song and your soul temporarily leaves your body.",
		"Friendly tip: you can adjust Note Offset in Options if notes feel early or late.",
		"Online Stream Optimized transfers only what the song needs so you play faster.",
		"You just know the beat drop is crazy when the camera zooms in slowly.",
		"Mashing works until the chart drops a single hurt note right in the middle.",
		"Remember: losing one match doesn't erase your aura. Rematch immediately.",
		"If your combo breaks at 999, legally you are allowed to stare at the ceiling.",
		"Hitting a clean trill feels better than winning an argument online.",
		"Someone out there is trying to FC this song with one hand. Stay humble.",
		"The speakers GF sits on must be made out of literal vibranium.",
		"Loading textures into VRAM so your frames stay butter smooth.",
		"If your roommate hears rapid clacking at 2 AM, they already know it's FNF.",
		"Tip: in Online Lobby, press arrows or WASD to emote with your character live!",
		"Pro tip: you can hand off DJ permissions in Online so your friend picks the next banger.",
		"When the opponent's turn goes so hard you start vibing and miss your own first note.",
		"Every FNF mod ever: Phase 1 is chill, Phase 3 destroys the universe.",
		"You can equip custom character skins in Online Multiplayer — flex responsibly.",
		"Reminder: practice mode exists and using it is not an L.",
		"Wait, is that a chart or a barcode?",
		"If you recognize a song from the first 0.3 seconds of the instrumental, you're cooked.",
		"Your fingers know the pattern even when your brain completely blanks out.",
		"Just put on headphones — rhythm games hit 10x harder with bass.",
		"When you hit a crazy jack section and immediately miss a single slow arrow after.",
		"Don't forget to blink. Seriously, blink right now.",
		"The charter woke up and chose violence on this difficulty.",
		"Speedrunning carpal tunnel any% (please stretch your hands).",
		"When the song title sounds innocent, expect 400 notes in the first 30 seconds.",
		"Hot take: Erect remixes go stupidly hard for no reason.",
		"If you're playing on 20:9 ultrawide, enjoy that extra stage peripheral vision.",
		"In-app updates keep your mods and saves untouched — zero reinstall headaches.",
		"That moment when you lock in so hard you stop hearing the outside world.",
		"Tip: if a mod is taking up gigabytes, run Optimize Mods from the Master Editor menu.",
		"Never underestimate a silent player with 18ms ping and a default BF skin.",
		"One does not simply play 'just one more song' at midnight.",
		"When your friend says 'trust me this chart is super easy' — it's never easy.",
		"Good luck, have fun, and try not to throw your controller.",
		"If a song has a fake-out ending, you already know Phase 2 is loading.",
		"Accuracy > mashing, unless it's a 9-key chart then may luck be with you.",
		"Muscle memory carrying you through a section you can't even read is peak gaming.",
		"Remember when we all thought Spookeez on Hard was the peak of difficulty?",
		"Loading audio streams asynchronously so the menu doesn't freeze on you.",
		"Pro move: set scroll speed to what feels readable, not just what looks fast.",
		"When the vocal chops sound like an actual language for 3 seconds.",
		"You're about to cook — or get cooked. Either way, the soundtrack slaps."
	];

	// structured combinatorial generators (18 * 16 * 5 = 1,440+ unique natural, witty FNF lines)
	static final GEN_SCENARIOS:Array<String> = [
		"Trying to FC a 220 BPM track",
		"Joining a 6-player Online lobby",
		"Surviving a Phase 3 transformation",
		"Hitting a clean double-jack pattern",
		"Dodging a bone attack on beat",
		"Playing Dad side on a modchart song",
		"Testing your brand-new custom skin",
		"Queueing an Erect remix at 2 AM",
		"Nailing a 500+ combo streak",
		"Reading a surprise scroll speed change",
		"Holding a 4-bar sustain note cleanly",
		"Jumping straight into Nightmare difficulty",
		"Competing for fewest misses in Online",
		"Playing a 4:3 retro-styled chart",
		"Clutching a tie-breaker on the last bar",
		"Rematching after losing by 50 points",
		"Switching from keyboard to touchscreen",
		"Surviving a sudden BPM double-up"
	];

	static final GEN_REACTIONS:Array<String> = [
		"is basically a certified aura test.",
		"requires at least 200% brainpower and zero distractions.",
		"is where real rhythm gamers lock in.",
		"will humble even the loudest trash-talker in chat.",
		"hits different when the bass drops on beat.",
		"is the fastest way to wake up your fingers.",
		"separates the casuals from the rhythm legends.",
		"is pure cinema when you actually pull it off.",
		"is way harder when your friend is yelling in voice chat.",
		"makes your heart rate match the song's BPM.",
		"feels illegal when you land all Sicks.",
		"is peak Friday Night Funkin' energy.",
		"is why headphones were invented.",
		"turns muscle memory into a superpower.",
		"deserves an instant replay clip.",
		"hits way harder with crisp 60+ FPS."
	];

	static final GEN_PREFIXES:Array<String> = [
		"",
		"Hot take: ",
		"Real talk: ",
		"Fun fact: ",
		"Pro tip: "
	];

	public static function getTotalTipCount():Int
	{
		return CURATED_TIPS.length + (GEN_SCENARIOS.length * GEN_REACTIONS.length * GEN_PREFIXES.length);
	}

	public static function getRandomTip():String
	{
		// 60% curated hand-crafted bangers, 40% combinatorial pool (1,530+ unique tips total)
		if (FlxG.random.bool(60))
		{
			return CURATED_TIPS[FlxG.random.int(0, CURATED_TIPS.length - 1)];
		}
		var pref = GEN_PREFIXES[FlxG.random.int(0, GEN_PREFIXES.length - 1)];
		var scen = GEN_SCENARIOS[FlxG.random.int(0, GEN_SCENARIOS.length - 1)];
		var react = GEN_REACTIONS[FlxG.random.int(0, GEN_REACTIONS.length - 1)];
		if (pref.length > 0)
			scen = scen.charAt(0).toLowerCase() + scen.substr(1);
		return '$pref$scen $react';
	}
}
