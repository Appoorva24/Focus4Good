import Foundation

struct ASMRData {
    private static let supabaseStorageBase = "https://lsmiangrepuunvpslmcj.supabase.co/storage/v1/object/public/asmr_audio"

    static let playlists: [ASMRPlaylist] = [
        ASMRPlaylist(
            title: "ADHD Focus Mode",
            subtitle: "Boost Concentration",
            purpose: "Helps users concentrate during studying, coding, reading, or work.",
            coverImageName: "adhd_focus",
            placeholderColorHex: "FF3B30",
            sounds: [
                AsmrSound(name: "Brown Noise", description: "Deep and consistent", category: "Noise", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/brown_noise.mp3", imageUrl: "brown_noise", durationSeconds: 600),
                AsmrSound(name: "Deep White Noise", description: "Full spectrum", category: "Noise", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/deep_white_noise.mp3", imageUrl: "white_noise", durationSeconds: 600),
                AsmrSound(name: "Pink Noise", description: "Balanced and soft", category: "Noise", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/pink_noise.mp3", imageUrl: "pink_noise", durationSeconds: 600),
                AsmrSound(name: "Soft Fan Noise", description: "Steady breeze", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/soft_fan_noise.mp3", imageUrl: "soft_fan", durationSeconds: 600),
                AsmrSound(name: "Airplane Cabin Hum", description: "In-flight ambience", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/airplane_cabin_hum.mp3", imageUrl: "airplane_noise", durationSeconds: 600),
                AsmrSound(name: "Coffee Shop Ambience", description: "Gentle chatter", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/coffee_shop_ambience.mp3", imageUrl: "coffeeshop_asmr", durationSeconds: 600),
                AsmrSound(name: "Library Ambience", description: "Quiet and studious", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/library_ambience.mp3", imageUrl: "library_ambience", durationSeconds: 600),
                AsmrSound(name: "Gentle Keyboard Typing", description: "Mechanical clicks", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/gentle_keyboard_typing.mp3", imageUrl: "keyboard_typing", durationSeconds: 600),
                AsmrSound(name: "Soft Rain", description: "Cozy focus", category: "Mix", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/soft_rain.mp3", imageUrl: "soft rain", durationSeconds: 600),
                AsmrSound(name: "Distant Train Ambience", description: "Rhythmic movement", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/adhd_focus_mode/distant_train_ambience.mp3", imageUrl: "distant_rain", durationSeconds: 600)
            ]
        ),
        ASMRPlaylist(
            title: "Calm an Overstimulated Mind",
            subtitle: "Find your peace",
            purpose: "For when the user feels overwhelmed, overstimulated, or mentally exhausted.",
            coverImageName: "stress",
            placeholderColorHex: "34C759",
            sounds: [
                AsmrSound(name: "Gentle Rain", description: "Light drizzle", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/gentle_rain.mp3", imageUrl: "gentle_rain", durationSeconds: 600),
                AsmrSound(name: "Ocean Waves", description: "Rhythmic waves", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/ocean_waves.mp3", imageUrl: "ocean_waves", durationSeconds: 600),
                AsmrSound(name: "Forest Birds", description: "Morning chorus", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/forest_birds.mp3", imageUrl: "forest_birds", durationSeconds: 600),
                AsmrSound(name: "Mountain Stream", description: "Flowing water", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/mountain_stream.mp3", imageUrl: "mountain_stream", durationSeconds: 600),
                AsmrSound(name: "Wind Through Trees", description: "Soft rustling", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/wind_through_trees.mp3", imageUrl: "wind_through_trees", durationSeconds: 600),
                AsmrSound(name: "Fireplace Crackling", description: "Warm and cozy", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/fireplace_crackling.mp3", imageUrl: "fireplace_crackling", durationSeconds: 600),
                AsmrSound(name: "Waterfall", description: "Continuous rush", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/waterfall.mp3", imageUrl: "waterfall", durationSeconds: 600),
                AsmrSound(name: "Light Thunderstorm", description: "Distant rumbles", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/light_thunderstorm.mp3", imageUrl: "light_thunderstorm", durationSeconds: 600),
                AsmrSound(name: "Bamboo Wind Chimes", description: "Gentle tones", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/bamboo_wind_chimes.mp3", imageUrl: "bamboo_wind_chimes", durationSeconds: 600),
                AsmrSound(name: "Soft River Flow", description: "Tranquil stream", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/calm_overstimulated_mind/soft_river_flow.mp3", imageUrl: "soft_river_flow", durationSeconds: 600)
            ]
        ),
        ASMRPlaylist(
            title: "Anxiety & Emotional Regulation",
            subtitle: "Soothe your soul",
            purpose: "Helps during anxiety, panic, emotional dysregulation, or after a stressful event.",
            coverImageName: "anxiety",
            placeholderColorHex: "007AFF",
            sounds: [
                AsmrSound(name: "Slow Ocean Waves", description: "Calm and steady", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/slow_ocean_waves.mp3", imageUrl: "slow_ocean_waves", durationSeconds: 600),
                AsmrSound(name: "Soft Rain on Window", description: "Gentle pitter-patter", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/soft_rain_on_window.mp3", imageUrl: "soft_rain_on_window", durationSeconds: 600),
                AsmrSound(name: "Deep Brown Noise", description: "Grounding and deep", category: "Noise", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/deep_brown_noise.mp3", imageUrl: "deep_brown_noise", durationSeconds: 600),
                AsmrSound(name: "Gentle Breathing Sound", description: "Inhale and exhale", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/gentle_breathing_sound.mp3", imageUrl: "gentle_breathing_sound", durationSeconds: 600),
                AsmrSound(name: "Singing Bowls", description: "Resonant tones", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/singing_bowls.mp3", imageUrl: "singing_bowls", durationSeconds: 600),
                AsmrSound(name: "Calm Wind", description: "Soft breeze", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/calm_wind.mp3", imageUrl: "calm_wind", durationSeconds: 600),
                AsmrSound(name: "Heartbeat Rhythm", description: "Steady and reassuring", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/heartbeat_rhythm.mp3", imageUrl: "heartbeat_rhythm", durationSeconds: 600),
                AsmrSound(name: "Soft Ambient Pads", description: "Ethereal synths", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/soft_ambient_pads.mp3", imageUrl: "soft_ambient_pads", durationSeconds: 600),
                AsmrSound(name: "Crackling Campfire", description: "Warm embers", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/crackling_campfire.mp3", imageUrl: "ChatGPT Image Jul 5, 2026 at 11_03_37 PM", durationSeconds: 600),
                AsmrSound(name: "Night Nature Sounds", description: "Crickets and owls", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/anxiety_emotional_regulation/night_nature_sounds.mp3", imageUrl: "night_nature_sounds", durationSeconds: 600)
            ]
        ),
        ASMRPlaylist(
            title: "ADHD Sleep Support",
            subtitle: "Drift off easily",
            purpose: "Helps users who struggle to turn off their thoughts before sleep.",
            coverImageName: "sleep",
            placeholderColorHex: "5856D6",
            sounds: [
                AsmrSound(name: "Brown Noise for Sleep", description: "Deep masking", category: "Noise", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/brown_noise_for_sleep.mp3", imageUrl: "brown_noise_for_sleep", durationSeconds: 600),
                AsmrSound(name: "Pink Noise", description: "Gentle masking", category: "Noise", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/pink_noise.mp3", imageUrl: "pink_noise_for_sleep", durationSeconds: 600, uniqueKey: "Pink Noise Sleep"),
                AsmrSound(name: "Heavy Rain", description: "Continuous downpour", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/heavy_rain.mp3", imageUrl: "heavy_rain", durationSeconds: 600),
                AsmrSound(name: "Fan Noise", description: "Steady mechanical hum", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/fan_noise.mp3", imageUrl: "fan_noise", durationSeconds: 600),
                AsmrSound(name: "Ocean at Night", description: "Dark and rhythmic", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/ocean_at_night.mp3", imageUrl: "ocean_at_night", durationSeconds: 600),
                AsmrSound(name: "Crickets at Night", description: "Summer evening", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/crickets_at_night.mp3", imageUrl: "cricket_at_night", durationSeconds: 600),
                AsmrSound(name: "Soft Wind", description: "Gentle midnight breeze", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/soft_wind.mp3", imageUrl: "soft_wind", durationSeconds: 600),
                AsmrSound(name: "Rain on Tent", description: "Cozy camping", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/rain_on_tent.mp3", imageUrl: "rain_on_tent", durationSeconds: 600),
                AsmrSound(name: "Fireplace at Night", description: "Subtle crackles", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/fireplace_at_night.mp3", imageUrl: "fireplace_at_night", durationSeconds: 600),
                AsmrSound(name: "Air Conditioner Hum", description: "Cool and steady", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/adhd_sleep_support/air_conditioner_hum.mp3", imageUrl: "air_conditioner_hum", durationSeconds: 600)
            ]
        ),
        ASMRPlaylist(
            title: "Dopamine & Flow Sessions",
            subtitle: "Stay engaged",
            purpose: "Keeps the brain engaged just enough during repetitive or boring tasks without becoming distracting.",
            coverImageName: "flow",
            placeholderColorHex: "FF9500",
            sounds: [
                AsmrSound(name: "Café + Rain Mix", description: "Perfect balance", category: "Mix", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/cafe_rain_mix.mp3", imageUrl: "cafe_rainmix", durationSeconds: 600),
                AsmrSound(name: "Forest Stream + Birds", description: "Lively nature", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/forest_stream_birds.mp3", imageUrl: "forest_stream", durationSeconds: 600),
                AsmrSound(name: "Soft Mechanical Hum", description: "Machine room", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/soft_mechanical_hum.mp3", imageUrl: "soft_mechanical_hum", durationSeconds: 600),
                AsmrSound(name: "Train Journey", description: "Rhythmic tracks", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/train_journey.mp3", imageUrl: "train_journey", durationSeconds: 600),
                AsmrSound(name: "Brown Noise + Keyboard", description: "Working ambience", category: "Mix", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/brown_noise_keyboard.mp3", imageUrl: "brownnoise+keyboard", durationSeconds: 600),
                AsmrSound(name: "Cozy Study Room Ambience", description: "Pages turning", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/cozy_study_room_ambience.mp3", imageUrl: "cozy_room", durationSeconds: 600),
                AsmrSound(name: "Rain + Thunder (Light)", description: "Dynamic weather", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/rain_thunder_light.mp3", imageUrl: "rain+thunder", durationSeconds: 600),
                AsmrSound(name: "Gentle Vinyl Crackle", description: "Vintage warmth", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/gentle_vinyl_crackle.mp3", imageUrl: "vinyl_crackle", durationSeconds: 600),
                AsmrSound(name: "Spacecraft Cabin Ambience", description: "Sci-fi focus", category: "Ambient", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/spacecraft_cabin_ambience.mp3", imageUrl: "spacecraft", durationSeconds: 600),
                AsmrSound(name: "Cozy Cabin Fireplace", description: "Wood crackling", category: "Nature", audioUrl: ASMRData.supabaseStorageBase + "/dopamine_flow_sessions/cozy_cabin_fireplace.mp3", imageUrl: "cabin_fireplace", durationSeconds: 600)
            ]
        )
    ]
}
