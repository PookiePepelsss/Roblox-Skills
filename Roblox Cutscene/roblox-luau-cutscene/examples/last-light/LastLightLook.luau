--!strict
-- Palette, moods, textures, and sounds of LAST LIGHT.

export type Mood = { top: Color3, middle: Color3, low: Color3, sun: Color3, ambient: Color3, key: Color3, brightness: number, ridge: Color3, saturation: number, contrast: number, tint: Color3 }
local rgb = Color3.fromRGB

local moods: { [string]: Mood } = {
	dusk = { top = rgb(38, 28, 74), middle = rgb(196, 84, 92), low = rgb(255, 172, 96), sun = rgb(255, 236, 190), ambient = rgb(118, 92, 122), key = rgb(255, 214, 178), brightness = 2.6, ridge = rgb(62, 36, 62), saturation = 0.12, contrast = 0.12, tint = rgb(255, 246, 240) },
	blood = { top = rgb(24, 6, 16), middle = rgb(140, 18, 26), low = rgb(255, 84, 40), sun = rgb(255, 190, 130), ambient = rgb(112, 58, 66), key = rgb(255, 176, 146), brightness = 2.4, ridge = rgb(38, 10, 18), saturation = 0.18, contrast = 0.2, tint = rgb(255, 236, 230) },
	ember = { top = rgb(14, 6, 14), middle = rgb(84, 18, 26), low = rgb(190, 58, 28), sun = rgb(255, 150, 90), ambient = rgb(92, 56, 66), key = rgb(255, 170, 130), brightness = 1.9, ridge = rgb(26, 8, 16), saturation = 0.16, contrast = 0.22, tint = rgb(255, 238, 232) },
	storm = { top = rgb(8, 12, 28), middle = rgb(34, 52, 88), low = rgb(112, 132, 164), sun = rgb(206, 224, 255), ambient = rgb(80, 92, 120), key = rgb(206, 222, 255), brightness = 2.1, ridge = rgb(16, 20, 36), saturation = 0, contrast = 0.18, tint = rgb(238, 244, 255) },
	void = { top = rgb(3, 3, 8), middle = rgb(16, 14, 28), low = rgb(66, 52, 82), sun = rgb(236, 226, 255), ambient = rgb(70, 66, 88), key = rgb(220, 216, 255), brightness = 1.8, ridge = rgb(6, 5, 12), saturation = -0.35, contrast = 0.28, tint = rgb(240, 240, 255) },
	dawn = { top = rgb(70, 120, 196), middle = rgb(255, 190, 140), low = rgb(255, 232, 178), sun = rgb(255, 252, 232), ambient = rgb(150, 136, 140), key = rgb(255, 232, 200), brightness = 3, ridge = rgb(116, 92, 112), saturation = 0.1, contrast = 0.06, tint = rgb(255, 250, 242) },
}

-- Roblox's licensed libraries (Pro Sound Effects, APM) and files that ship with the engine.
local sounds: { [string]: { any } } = { -- id, volume, speed, start
	wind = { "rbxassetid://8202539690", 0.5, 1 },
	punch = { "rbxasset://sounds/impact_explosion_03.mp3", 0.45, 2.3 },
	kick = { "rbxasset://sounds/impact_explosion_03.mp3", 0.7, 1.6 },
	heavy = { "rbxasset://sounds/impact_explosion_03.mp3", 1, 1.05 },
	boom = { "rbxassetid://9117876706", 0.9, 1.15 },
	explosion = { "rbxassetid://9126102254", 0.9, 1.1 },
	rubble = { "rbxassetid://9114221862", 0.8, 1.15 },
	charge = { "rbxassetid://9118747853", 1.2, 1.5 },
	fire = { "rbxassetid://9114429180", 0.9, 1.1 },
	beam = { "rbxassetid://9114429180", 1.1, 0.8 },
	clang = { "rbxassetid://9119747138", 0.9, 1.1 },
	draw = { "rbxassetid://9119747260", 1, 1.25 },
	click = { "rbxasset://sounds/snap.mp3", 1, 1.3 },
	cut = { "rbxasset://sounds/swordslash.wav", 1, 0.75 },
	slashes = { "rbxasset://sounds/swordlunge.wav", 0.8, 1.2 },
	swing = { "rbxasset://sounds/swordslash.wav", 0.5, 1.1 },
	whoosh = { "rbxasset://sounds/Rocket whoosh 01.wav", 0.35, 2 },
	thud = { "rbxasset://sounds/impact_explosion_03.mp3", 0.5, 0.8 },
	knuckles = { "rbxasset://sounds/snap.mp3", 0.4, 0.8 },
	growl = { "rbxassetid://9118747853", 0.9, 0.7 },
	steam = { "rbxassetid://9114429180", 0.3, 1.7 },
}

local textures: { [string]: string } = {
	spark = "rbxasset://textures/particles/sparkles_main.dds",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
	fire = "rbxasset://textures/particles/fire_main.dds",
	core = "rbxasset://textures/particles/explosion01_core_main.dds",
	flash = "rbxasset://textures/particles/explosion01_implosion_main.dds",
	cloud = "rbxasset://textures/particles/explosion01_smoke_main.dds",
}

return table.freeze({
	blue = rgb(90, 180, 255),
	red = rgb(255, 70, 40),
	white = Color3.new(1, 1, 1),
	moods = moods,
	sounds = sounds,
	textures = textures,
})
