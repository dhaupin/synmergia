# test_dialogue_weather_variants.gd - THE WEATHER DIALOGUE RECEIPT (T111, T114):
#
#   A. THE TABLE: DataService loads data/dialogue_variants/ and every row
#      names a real dialogue tree, an in-range node, that node's speaker,
#      a weather band from weather.gd STATES and (when set) a real named
#      weather event from data/weather_events/. Cleaned texts are pinned
#      by id; the no-technology voice and ASCII are enforced.
#   B. THE SEAM: DialogService swaps the spoken line when the band and the
#      named event match, and leaves the base line, speaker, choices and
#      other nodes alone when either does not.
#   C. THE LIVE READ: AmbienceDriver publishes named sky events from the
#      resolved state (storm_pack / fog_mystery / aurora_window / kp_gate)
#      and DialogService reads both band and events off the live driver.
#      T117 adds the two live routes: bloom_stir from the warm-season rain/
#      storm condition, kp_gate from the AURORA_BAND event layer (any state
#      at full aurora), both with named log lines and driven through _tick.
#
# Receipt-lore: script-mode law -- services are read from root; failures
# name the variant or dialogue id.
extends SceneTree

const StoreProbe = preload("res://tests/store_probe.gd")
const HOUSING_SVC := "res://core/services/housing_service.gd"

const WeatherScript = preload("res://core/frame/srv/weather.gd")
const SphericalScript = preload("res://core/frame/math/spherical.gd")
const DictStore = preload("res://adapters/persistence/dict_store.gd")


## A local body for the deed receipt: the housing door and DialogService both
## need a local player entity id (and the purse needs gold + gold_changed).
class DeedBody:
	extends Node
	signal gold_changed(new_gold: int)
	var entity_id: String = ""
	var display_name: String = ""
	var gold: int = 0


## Feed one fresh tempest Kp into the real resolve() path.
class FreshCosmic:
	extends RefCounted
	var last_kp: float = 7.0
	func has_fresh_kp(_day: float) -> bool:
		return true


## Records the named sky events the driver hands to its WeatherEvents sibling.
class RecordingEvents:
	extends Node
	var events: Array = []
	func on_sky_event(event_id: String, _state: Dictionary = {}) -> void:
		events.append(event_id)
	func on_weather_band_changed(_state: Dictionary) -> void:
		pass

var _pass: int = 0
var _fail: int = 0

## The authored variant table, pinned by id. Changing a line updates its pin
## in the same change; adding a line adds a pin.
const PINS := {
	"variant_apothecary_fog_n2": "Because the cove eats cork. Fog keeps the spray on the glass, and sea air needs different teas than the village draughts -- that is the whole trick.",
	"variant_apothecary_storm": "Storm coming over the cove. Sea air needs different teas than the village draughts -- keep the glass waxed and the salt out.",
	"variant_armorer_aurora": "The rack does not mind a lit sky. Every piece here was mended in a cold forge, and it will hold under an aurora the same as under a storm.",
	"variant_armorer_storm_n2": "I do. The Concord's rate book sets the price; my hands set the edge. The old machine ribs of Nexus Central have held worse than a storm.",
	"variant_concord_banker_fog_n2": "The old machine dug deep before it slept. Fog above Novo Concord changes nothing below the plaza -- we only keep the door.",
	"variant_concord_banker_storm": "The vault holds every posted rate, and the bullion sits under Novo Concord where the storm cannot reach it. Step up and leave the weather outside.",
	"variant_concord_smithy_fog": "Fog on the cove and city rates all the same. Bring me what is worn -- the damp finds every seam, and the bench is warm.",
	"variant_concord_smithy_storm_n1": "Blades, plate, the lot. The rate book is the Concord's, and the price does not change with the customer -- storm wind just pulls the bellows harder.",
	"variant_deep_warden_aurora": "A visitor, and the sky above the Deep Root is writing. The strata brightened before you landed; they always read the aurora first.",
	"variant_deep_warden_aurora_n1": "Under everything. The green world above has a hollow, and when the sky over the Deep Root lights, the whole inner wall answers.",
	"variant_deep_warden_storm_n2": "Strata glow. They breathe once a day, and they hum louder when a storm rolls over the Deep Root. The Akkan Horde kept the highland cairns; down here I keep the tide count.",
	"variant_elder_aurora": "Look up before you speak, young one. When the sky writes like this, the Concord's rule is simple: stand still, and read it.",
	"variant_elder_cloudy": "The fog has settled low on the Gloamwood this morning. Shapes watch from the treeline when it does -- the Concord says that is when the sky listens closest.",
	"variant_elder_fog_n2": "Fog on the Gloamwood, so the wolves will be bolder at the fence. A capable hand could earn good coin before the cloud lifts.",
	"variant_elder_rain": "Come in out of the wet, young one. Haven's roofs are keeping score of every drop, and the Gloamwood drinks deep on a day like this.",
	"variant_elder_storm": "A storm is walking down off the ridge, young one. Stay out of the Gloamwood until it passes -- the sky is loud today, and the treeline is listening.",
	"variant_elder_storm_n1": "We are a small community, but we have weathered many storms. The Home Ring is our east wall, the High Tarn feeds our water, and Haven Shore is the one flat landing a caravan trusts in weather like this.",
	"variant_ferryman_aurora_n2": "When the strait closed, four lengths of rock wall split the sea from the harbor folk. Under an aurora the Gull Island crossing reads calm, but the strait still remembers.",
	"variant_ferryman_cloudy": "Fog on the shoal. I know the channel by the sound of it, but today you keep to the moor pin.",
	"variant_ferryman_fog_n1": "The shoal took the barque once -- HER, the first one. In fog I know the channel by the sound of it, and I still say do not follow her in the dark.",
	"variant_ferryman_storm": "Strait's in a mood today. The barque still runs, but I'll not take her past the buoy with the wind in her teeth.",
	"variant_ferryman_storm_n3": "Mag marks crates the tide keeps lifting along the shoal. When the storm stirs the strait, haul three onto the headland before the turn or the sea keeps them.",
	"variant_fixer_fog": "Fog above, quiet below. You found this stall with nobody showing you -- that is the first thing I like about you.",
	"variant_fixer_storm_n1": "Scrap in, scrip out. When the storm shuts the upper markets, the deep ledger signs for itself. The Neutral roads carry what the Concord would rather not see. Look if you like.",
	"variant_herald_aurora": "The sky is writing. You picked a good hour to stand at the pillar -- look up first, then speak.",
	"variant_herald_aurora_n1": "A ledger made of stone, sealed under a lit sky. The deeds and degree stakes read the same, and the Novo Concord keeps its record whether the aurora writes or not.",
	"variant_herald_kp_gate_n3": "The pillar keeps its own ledger. When the tempest burns green, come back with a deed to seal - not a story about one.",
	"variant_herbalist_fog_n1": "Tinctures, salves, the usual -- grown or wrung, nothing conjured. Sea-glass jars for the strand, and keep the lids waxed while fog lifts the spores off the Gloamwood.",
	"variant_herbalist_fog_n5": "Stripped to the stalk, every bed of it. Fog on the Gloamwood Meadow means the Bloom is moving under the treeline. Four whole caps and I can read the roots.",
	"variant_herbalist_rain": "Wet weather brings the spores up. Keep the drying sill shut and mind your breathing on the Gloamwood road.",
	"variant_herbalist_storm": "Hear that wind? The Bloom stirs when the sky turns loud. I have salves for what walks out of the trees after.",
	"variant_herbalist_storm_n8": "Mind the tusks. A boar that has been eating mooncap roots fights harder, and a storm will push them down from the Gloamwood Meadow in droves.",
	"variant_jeweler_fog": "Do wash your hands first, dear. Fog on the Haven shore brings salt to the bench, and salt is the enemy of cut pearl.",
	"variant_jeweler_fog_n2": "The money, dear, was never in the gold -- it is in the sea. Fog over the trench brings abyss pearl up, and a Frostpine Stela setting pays for the Haven Shore roofs.",
	"variant_master_trainer_aurora_n2": "A signature is a promise about how you fight. You choose it at the tenth level and live with it -- even under a sky that writes.",
	"variant_master_trainer_fog": "Fog on the strand and your stance is still your own. Good. I teach the old arts the same in grey weather as in bright.",
	"variant_merchant_clear": "Sky's clear and the roads are dry. Good day to trade -- take a look around.",
	"variant_merchant_storm_n1": "Browse at your leisure. The storm keeps the roads quiet, so I buy unwanted items at fair prices and pay in coin, not in weather.",
	"variant_salvor_fog_n2": "Timber, ore, stone -- what the strait beats loose. Fog hides the wrecks, and the Golden Veldt Totem trade pays for what the shoal gives back.",
	"variant_salvor_storm": "The storm is stirring the Sundered Strait, and the shoal keeps what it takes. Rope, boots, and nerve -- you will want all three before the barque sails.",
	"variant_salvor_storm_n1": "Claims it, anyway. The storm keeps the first barque wedged in the shoal's spine. Nobody has paid my diving fee to find out -- and I do NOT lie about the fee.",
	"variant_smithy_fog_n1": "Work's the reason I keep the fire lit. Fog brings the damp into every seam, and steel that is only as honest as the person at the anvil will not hold against it.",
	"variant_smithy_storm": "Wind coming down off the Home Ring. Good weather for a hot forge -- Human Alliance steel is built to outlast the storm, not to shine in it. Come close and let's have a proper word.",
	"variant_strand_keeper_fog": "Fog sits on the baywalk and hides who comes in on the tide. I keep the ledger of every arrival, and today I am writing carefully.",
	"variant_strand_keeper_kp_gate_n2": "The Concord does not rule. It records. When the tempest burns green over the cove, the Herald keeps the stone and I keep the street honest around it.",
	"variant_strand_keeper_storm_n1": "Nexus Central. The Synthetic Collective works beneath the old machine's ribs -- timber against hull, conduit under plaza. In a storm the plaza keeps the water, and the workshop outlives its owner still.",
	"variant_strand_merchant_fog_n2": "Anything honest and haulable -- scrap, salvage, the odd thing the tide left you. Fog brings in flotsam from the Emberreach Arch, the Verdant Shrine, and the Pale Cairn roads alike.",
	"variant_strand_merchant_storm": "The cove carries everything, and a storm makes the crates dearer. What the village store stocks, I stock at city rates -- if the barque runs.",
	"variant_tidewright_storm": "Mind the tar bucket, the yard is wet through. Half this village's fence is my hand, and the other half is what the storm takes back; I drink to both.",
	"variant_tidewright_storm_n3": "Timber out of the reclaim I pay honest coin for, and salt pork if it is salted PROPERLY. A storm will test every fence between here and the Sundered Strait.",
	"variant_village_banker_fog_n2": "Coin, and the things adventurers lose to the sea. Fog on the Haven shore brings the salvage up, and a kept thing is a thing the tide cannot take twice.",
	"variant_village_banker_storm": "Storm at the walls, and the keep's walls are older than the Concord's ledger. Coin or keepsakes -- the vault holds both.",
	"variant_warden_trainer_aurora": "Feet square, blade steady. The sky writes, and the Academy's reach is long -- the basics are taught wherever a student stands.",
	"variant_warden_trainer_storm_n2": "Then square up. A skill is a promise about how you fight, and a storm is when the promise is tested. I will not make it for you.",
	"variant_apothecary_bloom": "Warm rain on the Gloamwood. The Bloom wakes in weather like this, and the first spores reach the cove by morning. Keep the sea-glass sealed.",
	"variant_apothecary_bloom_n2": "In warm rain the Bloom's spores climb the cove on the sea wind. That is why the violet seal stays on the shelf and the wax stays thick.",
	"variant_deep_warden_bloom": "Warm rain above the roots. The wall has been humming since before you landed -- the Bloom is stirring upstairs, and the Deep Root hears it first.",
	"variant_deep_warden_bloom_n7": "Louder than rain on stone. The Bloom is walking out of the trees above, and every root between here and the Gloamwood is passing the word down.",
	"variant_elder_bloom_n2": "Warm rain wakes the Bloom, young one. The Gloamwood keeps its own counsel, but today it is talking. Listen, and do not go past the fence.",
	"variant_herald_bloom": "Warm storm, and the Bloom is stirring in the Gloamwood. The pillar records it the same as any other sky -- a date, a direction, and a warning.",
	"variant_herald_bloom_n2": "The Concord does not judge the Bloom, but it does record it. A warm storm and a stirring Gloamwood go in the same ledger as any other sky.",
	"variant_herbalist_bloom": "Warm rain and a soft wind -- this is when the Bloom stirs. Mind the Gloamwood road; the bed caps are not the only thing walking out of the trees today.",
	"variant_herbalist_bloom_n9": "When the Bloom stirs, read the beds first. Stripped stalks mean it is hungry; bent stalks mean it is looking for something it lost.",
	"variant_tidewright_bloom": "Warm storm and the treeline pushing at the fence. I patch what the Bloom leans on, and I charge the same whether it is rain or roots doing the leaning.",
	"variant_warden_trainer_bloom": "Warm rain brings the Bloom up, and the Bloom does not fight fair. Feet square, blade steady -- the old arts are what keep a spore-cloud off your skin.",
	"variant_warden_trainer_bloom_n1": "The old arts were taught for weather like this. A Bloom stirring in warm rain is why the forms are short, clean and slow.",
	"variant_elder_kp_gate": "Look up, young one. The tempest has burned green over the ridge -- that is the gate, and the Concord keeps its rule steady for it. Stand still, read the sky, and do not walk into the Gloamwood tonight.",
	"variant_elder_kp_gate_b": "The sky has turned green over the Home Ring, young one. When the tempest gate opens, the old roads listen. Stay on the near side of the fence and keep your feet quiet.",
	"variant_elder_kp_gate_c": "You picked a rare hour to knock. The aurora is full and the tempest has opened the green gate. In weather like this Haven keeps its lamps low and its ledger close.",
	"variant_elder_kp_gate_d": "Hear that hum under the wind? The green gate is open overhead. The Concord says stand still and read it; I say stay where I can see you until it closes.",
	"variant_elder_kp_gate_n3": "Under a green gate the Gloamwood leans closer, young one. The old roots remember the road that opened before Haven had a fence. Do not walk the treeline tonight.",
	"variant_elder_kp_gate_n5": "The Home Ring was raised to hold weather like this, and the green gate tests it. The east wall stands, the tarn stays cold, and Haven Shore keeps its landing. That is all the Concord needs from us tonight.",
	"variant_deep_warden_kp_gate": "A visitor, and the sky above the Deep Root has opened. The tempest has burned green -- that is the gate, and the wall reads it before any of us. Stand clear of the cistern lip and listen.",
	"variant_deep_warden_kp_gate_b": "The strata are bright as a forge and the green gate is open overhead. When the tempest writes on the sky, the deep answers on the wall. You are standing in the middle of it.",
	"variant_deep_warden_kp_gate_c": "Look up through the hollow. The aurora is full and the green gate is open. The old keepers called it the hour the stone remembers; down here I call it a reason to count twice.",
	"variant_deep_warden_kp_gate_d": "You came down at a loud hour. The green gate is open above the roots, and the whole wall is humming. Keep your voice low and your footing sure -- the deep notices guests on a night like this.",
	"variant_deep_warden_kp_gate_n1": "The green gate is open over the hollow, and the inner wall answers. When the tempest burns like this, the whole skin of the world remembers its seam. That is what you are standing under.",
	"variant_deep_warden_kp_gate_n10": "On a green gate night, do what the old keepers did: stand still, keep your lamp low, and count what the wall shows you. The gate is open, not broken. Let it close on its own.",
	"variant_elder_storm_b": "The ridge is groaning, young one. Rain will follow the wind before long -- get your business done and be under a roof when it breaks.",
	"variant_salvor_storm_b": "Wind on the strait and the shoal moving under it. If you mean to dive, wait for the turn; if you mean to buy, the rope is dry and the price is fair.",
	"variant_ferryman_cloudy_b": "Fog thick enough to drink. The barque waits at the moor pin until it lifts -- I will not row blind past a buoy I cannot see.",
	"variant_ferryman_storm_b": "Hear the wind in the rigging? The barque holds at the pin until it eases. If you want the island today, you will want patience and a dry cloak.",
	"variant_herald_deed_hearthstone": "You signed for the Hearthstone Meadow deed, did you? Good soil and close to the market. The Concord has your name on the page now; that means you are staying long enough to mind a fence. I will keep the ink fresh.",
	"variant_herald_deed_hearthstone_n1": "A ledger that happens to be made of stone. Steed deeds and degree stakes are sealed at this pillar, and your Hearthstone Meadow deed sits on the page by the market road. Proof you did the thing, not a promise that you will.",
	"variant_herald_deed_hearthstone_n2": "The Concord keeps attention, not verdicts. Your name on the Hearthstone Meadow page means I will read that page first when you come back with the next thing worth writing. A deed is a record of staying; we file it the same as the rest.",
	"variant_herald_deed_saltwind_n1": "A ledger that happens to be made of stone. Steed deeds and degree stakes are sealed at this pillar, and your Saltwind Shelf deed sits on the page with the long view. Proof you did the thing, not a promise that you will.",
	"variant_herald_deed_saltwind_n2": "The Concord keeps attention, not verdicts. Your Saltwind Shelf deed is a quiet entry on a wind-scoured page, and I will keep the ink from fading while you build there. A clean sheet is a record too, but a sealed deed reads longer.",
	"variant_herald_deed_pinewatch_n1": "A ledger that happens to be made of stone. Steed deeds and degree stakes are sealed at this pillar, and your Pinewatch Terrace deed sits on the highland page under the dark pines. Proof you did the thing, not a promise that you will.",
	"variant_herald_deed_pinewatch_n2": "The Concord keeps attention, not verdicts. Your Pinewatch Terrace page asks for timber and patience; the Concord has your name on it, and I will remember it when the next page is cut.",
	"variant_herald_deed_saltwind": "The Saltwind Shelf deed is yours, then? A wind-scoured shelf with few neighbors and a long view. The Concord has your name on it. That is a quiet place to build a door, and a steady hand to keep it.",
	"variant_herald_deed_pinewatch": "You sealed the Pinewatch Terrace deed. Dark pines on the highland road, under a long sky -- a place that asks for timber and patience. The Concord has your name written there now; I will remember it when the next page is cut.",
	"variant_village_banker_storm_b": "Wind at the shutters and coin in the vault. Keep your business short and your hood up -- the keep does not open its doors twice for the same storm.",
	"variant_concord_banker_storm_b": "Storm on the plaza, and the rate book stays dry. The vault keeps its hours whether the sky is loud or quiet. Step up and state your business.",
	"variant_smithy_storm_b": "Hear that wind off the ridge? Good weather to stand by a hot forge. If you have business with me, speak up before the bellows drown you out.",
	"variant_concord_smithy_fog_b": "Fog on the cove and the bellows still breathing. Bring me a piece that is worn, not a piece that is wet. The rate book does not change for weather.",
	"variant_elder_lore_haven": "The record of this village says it plainly: {lore_detail}. We only keep it standing.",
	"variant_elder_band_regolith": "You have set foot on the pale stone. The record says {lore_detail}. The landing flat is only the start of it, young one.",
	"variant_elder_band_crater": "You went down into the moon's bowl? The record says {lore_detail}. Cold water at the bottom, and you climbed back out.",
	"variant_elder_band_rim": "You have been up on the moon's rim? The record says {lore_detail}. The old roads reach farther than Haven's fence, young one, and you have walked one to its edge.",
	"variant_warden_lore_camp": "You are standing on {lore_detail}. The rest is what I keep.",
	"variant_warden_band_crag": "You came back through the crag ring. The record says {lore_detail}. I count every slab on my rounds, and now you have walked them too.",
	"variant_warden_band_grove": "You walked the dead grove. The record says {lore_detail}. I count those trunks on every circuit, and you have counted them now.",
	"variant_warden_band_mycelium": "You walked the mycelium field. The record says {lore_detail}. The caps brighten for a steady step, and you carried one through them.",
	"variant_warden_band_stalagmite": "You came back from the stalagmite runs. The record says {lore_detail}. Mind the lanes; the tall ones I mark myself, and you passed them clean.",
	"variant_warden_band_grasses": "You crossed the dark meadow. The record says {lore_detail}. It is the one soft stretch down here, and you walked it without a stumble.",
	"variant_herald_lore_nexus": "The pillar's record names this place plainly: {lore_detail}. We only keep the ledger.",
	"variant_herald_band_crag": "The Concord keeps a ledger of walked ground, and yours has a new line. It says {lore_detail}. The Warden counts the slabs on his rounds; I write the count down.",
	"variant_herald_band_grove": "Word came up from the camp with your name on it. The ledger says {lore_detail}. The Warden walks those trunks on every circuit, and your step is recorded beside his.",
	"variant_herald_band_mycelium": "A walk through the pale caps is now on the pillar's page. It says {lore_detail}. The caps answer a steady step, and the Concord answers a steady walk.",
	"variant_herald_band_stalagmite": "The record has you in the stone lanes. It says {lore_detail}. The tall ones keep a walker honest, and you came back to have it written.",
	"variant_herald_band_grasses": "The Concord writes down every path, even the soft ones. This line says {lore_detail}. A dark meadow with no harvest is still ground worth crossing.",
	"variant_herald_band_regolith": "You have walked the pale stone, and the ledger has the line. It says {lore_detail}. The dust keeps no road, but the record keeps your track.",
	"variant_herald_band_crater": "The record shows a path down into the moon's bowl. It says {lore_detail}. Cold water at the bottom and a long climb out, and the Concord writes both.",
	"variant_herald_band_rim": "You stood on the moon's rim, and the pillar has the line. It says {lore_detail}. The old roads reach far; the record reaches with them.",
	"variant_salvor_lore_strait": "The record names this water plainly: {lore_detail}. The shoal has been taking hulls since.",
	"variant_warden_next_place": "I keep the count of walked ground. The record says: {next_unwalked}. Go put your feet on it, and the count follows.",
	"variant_warden_next_place_done": "I keep the count of walked ground. The record says: {next_unwalked}. You have done what the camp asks.",
	"variant_elder_next_place": "There is still ground beyond Haven's fence that you have not walked, young one. Read it plainly: {next_unwalked}.",
	"variant_elder_next_place_done": "You have walked every place the record keeps, young one. The record says: {next_unwalked}.",
	"variant_herald_next_place": "The Concord keeps a record of every place a walker has stood. The record says: {next_unwalked}. The pillar writes the next line when you earn it.",
	"variant_herald_next_place_done": "The pillar has a line for every place the record keeps, and yours are all written. The record says: {next_unwalked}.",
	"variant_ferryman_next_place": "Where should you walk? I know the ford, the moor pin and the seaward buoy -- those are water's roads, not yours. The record says: {next_unwalked}. Walk it on foot and tell me what the tide missed.",
	"variant_ferryman_next_place_b": "You ask a ferryman for dry roads? Fair enough -- I hear where travellers are headed before they say it. The record says: {next_unwalked}. Go on, then.",
	"variant_ferryman_next_place_done": "You have walked every place the record keeps -- more than the barque can say. The record says: {next_unwalked}. Rest your boots at the moor pin.",
	"variant_jeweler_next_place": "Where should you walk, dear? I know where the sea pays and where the bench pays, and neither one is a road. The record says: {next_unwalked}. Go and see what it is worth.",
	"variant_jeweler_next_place_b": "You are asking a jeweler where to walk? Walk where the ground has not seen you yet, dear. The record says: {next_unwalked}. Lift your heels and come back with something to show.",
	"variant_jeweler_next_place_done": "Every place the record keeps has seen your heels, dear. The record says: {next_unwalked}. That is a rarer thing than a clean pearl.",
	"variant_warden_hint_back": "You asked where to walk, and you went to {hinted_place} -- {hinted_detail}. I keep the count of walked ground, and the count has moved since you stood here. That is how it should be.",
	"variant_elder_hint_back": "You went out to {hinted_place} -- {hinted_detail} -- and came back, young one? The fence looks different after a walk like that. Come in and tell me what you saw.",
	"variant_herald_hint_back": "You asked the pillar where to walk, and {hinted_place} is on your page now -- {hinted_detail}. The Concord writes a walked place the same as any other, but I remember who asked first.",
	"variant_ferryman_hint_back": "Back at the moor pin already? You walked to {hinted_place}, then -- {hinted_detail}. Good. The tide keeps its word for those who keep theirs.",
	"variant_ferryman_hint_back_b": "You took the road I named -- {hinted_place} -- {hinted_detail}. Dry ground under your boots and a story for the crossing. I will take that trade.",
	"variant_jeweler_hint_back": "You went to {hinted_place} -- {hinted_detail}? Good. A road walked is worth more than a road talked about, and I do not say that to everyone who leans on this bench.",
	"variant_jeweler_hint_back_b": "Back from {hinted_place} -- {hinted_detail}, dear? Then you have seen something worth the walking. Do not drip on the pearl.",
	"variant_warden_next_place_b": "You ask again, and the record still keeps an unwalked place. It says: {next_unwalked}. I count what is walked; only your boots can make the count move.",
	"variant_elder_next_place_b": "Still restless, young one? There is ground past the fence that has not met your feet. Read it plainly: {next_unwalked}.",
	"variant_herald_next_place_b": "The pillar does not change its answer for a second asking. The record says: {next_unwalked}. A walked place writes its own line.",
	"variant_salvor_next_place": "Where should you walk? I only know what the tide gives back, and that is no road. The record says: {next_unwalked}. Walk it on dry ground and come back with something to show.",
	"variant_salvor_next_place_done": "Every place the record keeps has seen your boots, and I have nothing left to haul from it. The record says: {next_unwalked}. Sit down before the tide changes its mind.",
	"variant_salvor_hint_back": "You asked where to walk and you went to {hinted_place} -- {hinted_detail}. Good. I trust a pair of boots that come back muddy more than a promise that stays dry.",
	"variant_tidewright_next_place": "Where should you walk? I know the yard and the moor bank and the fence that keeps them apart, and that is about the reach of me. The record says: {next_unwalked}. Go and see what stands there, and come back with your boots dry.",
	"variant_tidewright_next_place_done": "You have walked every place the record keeps -- more ground than my fence ever held. The record says: {next_unwalked}. Rest your boots while the timber dries.",
	"variant_tidewright_hint_back": "You asked where to walk and came back from {hinted_place} -- {hinted_detail}. Good. I have fitted a fence to less sure feet than yours. Sit by the tar bucket and tell me what the road is like.",
	"variant_moor_keeper_next_place": "Where should you walk? I know the gulls and the moor pin and the black sand, and the rest is beyond my rock. The record says: {next_unwalked}. Go put your boots on it and come back and tell me what the wind left there.",
	"variant_moor_keeper_next_place_done": "You have walked every place the record keeps, and the gulls have seen more of it than I have. The record says: {next_unwalked}. Sit by the moor pin and let the wind rest you.",
	"variant_moor_keeper_hint_back": "You asked where to walk, and you went to {hinted_place} -- {hinted_detail}. The gulls kept their ledges while you were gone. That is a fair trade for a walk.",
	"variant_cairn_watcher_next_place": "The plateau is quiet, but the world past it is not. I keep the cairns, not the map, so read the record: {next_unwalked}. Climb down and walk it, then come back and tell me what you saw.",
	"variant_cairn_watcher_next_place_done": "Every place the record keeps has known your steps. The record says: {next_unwalked}. Stay on the plateau a while and watch the strait with me.",
	"variant_cairn_watcher_hint_back": "You went to {hinted_place} -- {hinted_detail}. The cairns on this plateau do not move, but a person who has walked that far comes back with different eyes. Tell me what you saw out there.",
	"variant_gateward_next_place": "The gate is watched, not the whole road. I know the cairns and the holds, and the record keeps the rest: {next_unwalked}. Walk it, and the gate will hear your boots on the way back.",
	"variant_gateward_next_place_done": "You have walked every place the record keeps, and the road has fewer corners for you now. The record says: {next_unwalked}. Stand a while by the gate and let the wind pass.",
	"variant_gateward_hint_back": "You asked where to walk, and you went to {hinted_place} -- {hinted_detail}. The gate does not open for everyone, but it notes who comes back. You came back.",
	"variant_stair_keeper_next_place": "The stair climbs higher than my lantern reaches, and the record keeps the places beyond it. Read what it says: {next_unwalked}. Go and walk it, then warm your hands by the embers.",
	"variant_stair_keeper_next_place_done": "You have walked every place the record keeps, higher and lower than my stair. The record says: {next_unwalked}. Rest by the embers; the wind can wait for once.",
	"variant_stair_keeper_hint_back": "You went out to {hinted_place} -- {hinted_detail}. The embers had burned low by the time you came back. Sit down and tell me what the road showed you.",
	"variant_haven_hull_keeper_next_place": "Where should you walk? I know the rib line and the amber windows, and the lane out toward the old Concord road, but the record keeps the rest. Read it: {next_unwalked}. Go and see what stands beyond the fence, then come back and tell me whether the shutters held.",
	"variant_haven_hull_keeper_next_place_done": "You have walked every place the record keeps, and more ground than the hull ever sheltered. The record says: {next_unwalked}. Rest here by the rib line while the lamps burn low.",
	"variant_haven_hull_keeper_hint_back": "You asked where to walk, and you went to {hinted_place} -- {hinted_detail}. The lamps in the amber windows were still lit when you came back. Sit on the step and tell me what the road showed you.",
	"variant_meadowhaven_fieldward_next_place": "Where should you walk? I know the fence, the lane and the wolf tracks through the grass, and the record keeps the rest of the ground. It says: {next_unwalked}. Walk it, then come back and tell me what the wind left there.",
	"variant_meadowhaven_fieldward_next_place_done": "Every place the record keeps has felt your boots, and the meadow has fewer tracks left to show you. The record says: {next_unwalked}. Stay out of the grass a while and let the ridge wind pass.",
	"variant_meadowhaven_fieldward_hint_back": "You asked where to walk, and you went to {hinted_place} -- {hinted_detail}. The wolf tracks were still fresh when you came back. Tell me what the road showed you.",
	"variant_gloamwood_woodcutter_next_place": "Where should you walk? I know the cutting paths and the treeline, and the mist hides the rest from me. The record says: {next_unwalked}. Walk it before dusk, then come back and tell me what you saw.",
	"variant_gloamwood_woodcutter_next_place_done": "You have walked every place the record keeps, and the forest has no path left to hide from you. The record says: {next_unwalked}. Rest your legs while the mist thins.",
	"variant_gloamwood_woodcutter_hint_back": "You went out to {hinted_place} -- {hinted_detail}. The mist had lifted a little when you came back. Sit on the woodpile and tell me what the path was like.",
	"variant_wreck_diver_next_place": "Where should you walk? I know the channel, the shoal and the headland path, and the rest is dry ground I leave to you. The record says: {next_unwalked}. Walk it and come back with the salt still on your boots.",
	"variant_wreck_diver_next_place_done": "You have walked every place the record keeps, and the channel has fewer secrets than your boots have miles. The record says: {next_unwalked}. Sit on the moor post and watch the tide turn.",
	"variant_wreck_diver_hint_back": "You asked where to walk, and you went to {hinted_place} -- {hinted_detail}. The ferry bell was still carrying when you came back. Tell me what the dry road showed you.",
	"variant_veldt_herder_next_place": "Where should you walk? I know the veldt and the totem and the road the herders take, but the record keeps the rest of the ground. It says: {next_unwalked}. Walk it, then come back and tell me what grew there.",
	"variant_veldt_herder_next_place_done": "You have walked every place the record keeps, and the grass has seen more of you than it has of my herd. The record says: {next_unwalked}. Rest by the totem while the animals graze.",
	"variant_veldt_herder_hint_back": "You asked where to walk, and you went to {hinted_place} -- {hinted_detail}. The herd had moved to the high grass by the time you came back. Sit and tell me what the road showed you.",
}

const VOICE_FORBIDDEN := ["tech", "magic", "god", "ai ", " sentience", "pvp"]


func _initialize() -> void:
	await process_frame
	await process_frame
	_run()


func _check(cond: bool, what: String) -> void:
	if cond:
		_pass += 1
		print("  PASS " + what)
	else:
		_fail += 1
		print("  FAIL " + what)


func _ascii(s: String) -> bool:
	for i in s.length():
		if s.unicode_at(i) > 127:
			return false
	return true


func _band_names() -> Array:
	var out: Array = []
	for st in WeatherScript.STATES:
		out.append(str(st.get("name", "")))
	return out


func _voice_hits(desc: String) -> Array:
	var low := " " + desc.to_lower() + " "
	var hits: Array = []
	for tok in VOICE_FORBIDDEN:
		if low.find(tok) >= 0:
			hits.append(tok.strip_edges())
	return hits


## Shortest choice path from node 0 to `target` that does not open a panel.
func _path_to(tree_res, target: int) -> Array:
	if target == 0:
		return []
	var queue: Array = [[0, []]]
	var seen := {0: true}
	while not queue.is_empty():
		var item: Array = queue.pop_front()
		var at: int = int(item[0])
		var path: Array = item[1]
		var choices: Array = tree_res.get_choices(at)
		for ci in range(choices.size()):
			var ch: Dictionary = choices[ci]
			var nxt: int = int(ch.get("next_node", -1))
			if nxt < 0 or nxt >= tree_res.nodes.size():
				continue
			var atype: int = int(ch.get("action_type", 0))
			if atype in [6, 7, 17]:
				continue
			var np: Array = path.duplicate()
			np.append(ci)
			if nxt == target:
				return np
			if not seen.has(nxt):
				seen[nxt] = true
				queue.append([nxt, np])
	return []


func _run() -> void:
	var ds = root.get_node_or_null("DataService")
	var dlg = root.get_node_or_null("DialogService")
	_check(ds != null, "DataService autoload present")
	_check(dlg != null, "DialogService autoload present")
	if ds == null or dlg == null:
		_finish()
		return

	# --- A. THE TABLE ---
	var rows: Array = ds.get_all_dialogue_variants()
	var event_ids: Array = []
	for ev in ds.get_all_weather_events():
		event_ids.append(str(ev.id))
	var plot_ids: Array = []
	if ds.has_method("get_housing_catalog"):
		var catalog = ds.get_housing_catalog()
		if catalog != null:
			for pr in catalog.plots:
				plot_ids.append(str(pr.get("id", "")))
	_check(rows.size() == PINS.size(), "variant catalog loads (%d rows)" % rows.size())
	var bands := _band_names()
	var bad_fields: Array = []
	var bad_voice: Array = []
	var bad_refs: Array = []
	var pinned_ok: Array = []
	for row in rows:
		var vid := str(row.get("id"))
		if not PINS.has(vid) or str(row.get("text")) != str(PINS[vid]):
			pinned_ok.append(vid)
		var band := str(row.get("weather_band"))
		var event_id := str(row.get("weather_event"))
		var deed_plot := str(row.get("deed_plot"))
		var lore_zone := str(row.get("lore_zone"))
		var last_band := str(row.get("last_band"))
		var next_unwalked := str(row.get("next_unwalked"))
		var hint_return := str(row.get("hint_return"))
		var tree := str(row.get("dialogue_id"))
		var idx: int = int(row.get("node_index"))
		var spk := str(row.get("speaker"))
		var txt := str(row.get("text"))
		if band != "" and not bands.has(band):
			bad_fields.append("%s band=%s" % [vid, band])
		if band == "" and event_id == "" and deed_plot == "" and lore_zone == "" and last_band == "" and next_unwalked == "" and hint_return == "":
			bad_fields.append("%s has no condition" % vid)
		if next_unwalked != "" and next_unwalked not in ["some", "none"]:
			bad_fields.append("%s next_unwalked=%s" % [vid, next_unwalked])
		if next_unwalked != "" and txt.find("{next_unwalked}") < 0:
			bad_fields.append("%s next line has no {next_unwalked}" % vid)
		if hint_return != "" and hint_return not in ["arrived"]:
			bad_fields.append("%s hint_return=%s" % [vid, hint_return])
		if hint_return != "" and txt.find("{hinted_place}") < 0:
			bad_fields.append("%s callback line has no {hinted_place}" % vid)
		if hint_return != "" and txt.find("{hinted_detail}") >= 0:
			if not ds.has_method("get_place_detail") or str(ds.get_place_detail(str(ds.next_unwalked_place([]).get("place_id", "")))) == "":
				bad_fields.append("%s callback detail empty" % vid)
		if event_id != "" and not event_ids.has(event_id):
			bad_fields.append("%s event=%s" % [vid, event_id])
		if event_id == "" and band != "" and band != "clear" and deed_plot == "":
			bad_fields.append("%s band=%s has no named weather event" % [vid, band])
		if deed_plot != "" and not plot_ids.has(deed_plot):
			bad_fields.append("%s deed_plot=%s" % [vid, deed_plot])
		if lore_zone != "":
			if ds.get_zone(lore_zone) == null:
				bad_fields.append("%s lore_zone=%s" % [vid, lore_zone])
			if txt.find("{lore_detail}") < 0:
				bad_fields.append("%s lore line has no {lore_detail}" % vid)
			if not ds.has_method("get_lore_detail") or str(ds.get_lore_detail(lore_zone)) == "":
				bad_fields.append("%s lore detail empty" % vid)
		if last_band != "":
			if ds.get_lore_for_place(last_band).is_empty():
				bad_fields.append("%s last_band=%s" % [vid, last_band])
			if txt.find("{lore_detail}") < 0:
				bad_fields.append("%s band line has no {lore_detail}" % vid)
			if not ds.has_method("get_lore_detail") or str(ds.get_lore_detail(last_band)) == "":
				bad_fields.append("%s band detail empty" % vid)
		if not vid.begins_with("variant_"):
			bad_fields.append("%s id prefix" % vid)
		if txt.strip_edges() == "" or not _ascii(txt):
			bad_fields.append("%s text" % vid)
		var vh: Array = _voice_hits(txt)
		if not vh.is_empty():
			bad_voice.append("%s %s" % [vid, str(vh)])
		var tree_res = dlg.get_dialogue(tree)
		if tree_res == null:
			bad_refs.append("%s -> %s" % [vid, tree])
		else:
			if idx < 0 or idx >= tree_res.nodes.size():
				bad_refs.append("%s node=%d" % [vid, idx])
			else:
				var node: Dictionary = tree_res.get_node(idx)
				if str(node.get("speaker", "")) != spk:
					bad_refs.append("%s speaker=%s (node says %s)" % [vid, spk, str(node.get("speaker", ""))])
		if row.applies_to(band, [event_id] if event_id != "" else [], tree, idx, spk, deed_plot, lore_zone, last_band, next_unwalked, hint_return) != true:
			bad_fields.append("%s does not apply to its own key" % vid)
		if last_band != "":
			if row.applies_to(band, [], tree, idx, spk, "", lore_zone, "") != false:
				bad_fields.append("%s applies with no walked band" % vid)
			var other_band := "biome_moon_crater" if last_band != "biome_moon_crater" else "biome_moon_rim"
			if row.applies_to(band, [], tree, idx, spk, "", lore_zone, other_band) != false:
				bad_fields.append("%s applies after a different band" % vid)
			if row.applies_to(band, [], tree, idx, spk, "", "zone_not_here", last_band) != false:
				bad_fields.append("%s applies outside its lore zone" % vid)
		elif deed_plot != "":
			if row.applies_to(band, [], tree, idx, spk, "plot_not_held", lore_zone) != false:
				bad_fields.append("%s applies without its deed" % vid)
		elif lore_zone != "":
			if row.applies_to(band, [], tree, idx, spk, "", "zone_not_here") != false:
				bad_fields.append("%s applies outside its lore zone" % vid)
			if row.applies_to("fog", [], tree, idx, spk, "", lore_zone) != true:
				bad_fields.append("%s does not apply in its lore zone" % vid)
		elif next_unwalked != "":
			var other_state := "none" if next_unwalked == "some" else "some"
			if row.applies_to(band, [], tree, idx, spk, "", lore_zone, "", other_state) != false:
				bad_fields.append("%s applies to the other unwalked state" % vid)
		elif hint_return != "":
			if row.applies_to(band, [], tree, idx, spk, "", "", "", "", "") != false:
				bad_fields.append("%s applies with no pending hint or visited place" % vid)
		else:
			if row.applies_to("fog", [event_id], tree, idx, spk) != false:
				bad_fields.append("%s applies to an unknown band" % vid)
		if str(row.get("text")).length() < 20:
			bad_fields.append("%s too short" % vid)
	_check(pinned_ok.is_empty(), "every variant text is pinned: %s" % str(pinned_ok))
	_check(bad_fields.is_empty(), "every variant row names a real band/event/prefix/ASCII text: %s" % str(bad_fields))
	_check(bad_refs.is_empty(), "every variant row resolves its dialogue, node and speaker: %s" % str(bad_refs))
	_check(bad_voice.is_empty(), "every variant line keeps the no-technology voice: %s" % str(bad_voice))

	# --- B. THE SEAM ---
	var swap_bad: Array = []
	var seam_pm = root.get_node_or_null("PlayerManager")
	var seam_deed_body := DeedBody.new()
	seam_deed_body.entity_id = "dialogue_deed_probe"
	root.add_child(seam_deed_body)
	for row in rows:
		var vid := str(row.get("id"))
		var band := str(row.get("weather_band"))
		var event_id := str(row.get("weather_event"))
		var deed_plot := str(row.get("deed_plot"))
		var lore_zone := str(row.get("lore_zone"))
		var last_band := str(row.get("last_band"))
		var next_unwalked := str(row.get("next_unwalked"))
		var hint_return := str(row.get("hint_return"))
		var tree := str(row.get("dialogue_id"))
		var idx: int = int(row.get("node_index"))
		var tree_res = dlg.get_dialogue(tree)
		if deed_plot != "":
			StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {deed_plot: {"plot_id": deed_plot, "owner_id": "dialogue_deed_probe"}})
		else:
			StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
		if seam_pm != null and seam_pm.has_method("set_local_player"):
			seam_pm.set_local_player(seam_deed_body if deed_plot != "" or next_unwalked != "" or hint_return != "" else null)
		var seam_zm = root.get_node_or_null("ZoneManager")
		var seam_hint_place: Dictionary = ds.next_unwalked_place([]) if hint_return != "" else {}
		if seam_zm != null and seam_zm.has_method("clear_session_visits"):
			seam_zm.clear_session_visits("dialogue_deed_probe")
			if next_unwalked == "none":
				for lore_row in ds.get_all_lore():
					var place_id := str(lore_row.get("zone_id", ""))
					if place_id == "":
						place_id = str(lore_row.get("band_id", ""))
					if place_id != "":
						seam_zm.note_place_visit(place_id, "dialogue_deed_probe")
			if hint_return != "":
				seam_zm.note_place_visit(str(seam_hint_place.get("place_id", "")), "dialogue_deed_probe")
		dlg.set_local_place_override(lore_zone)
		dlg.set_last_band_override(last_band)
		dlg.set_weather_band_override(band)
		dlg.set_weather_event_override(event_id)
		var path := _path_to(tree_res, idx)
		if path.is_empty() and idx > 0:
			swap_bad.append("%s unreachable node %d" % [vid, idx])
			continue
		dlg.reset_talk_memory()
		var seam_qos = root.get_node_or_null("QoSService")
		if seam_qos != null and "_rate_limit_buckets" in seam_qos:
			seam_qos._rate_limit_buckets.erase("dialogue_deed_probe")
		var seam_gate = root.get_node_or_null("GateService")
		if seam_gate != null and seam_gate.has_method("reset"):
			seam_gate.reset("dialogue_deed_probe", "qos", "dialogue")
		# Rows with a higher visit_ordinal are reached on a later talk to the
		# same node: walk the earlier talks first, then check this row.
		var warm_ok := true
		for warm in range(int(row.get("visit_ordinal"))):
			if hint_return != "":
				dlg.note_hint_choice(tree, str(seam_hint_place.get("place_id", "")), str(seam_hint_place.get("title", "")))
			if not dlg.start_dialogue(str(tree_res.npc_id), tree):
				warm_ok = false
				break
			for ci in path:
				dlg.select_choice(int(ci))
			dlg.end_dialogue()
		if hint_return != "":
			dlg.note_hint_choice(tree, str(seam_hint_place.get("place_id", "")), str(seam_hint_place.get("title", "")))
		if not warm_ok or not dlg.start_dialogue(str(tree_res.npc_id), tree):
			swap_bad.append("%s start failed" % vid)
			continue
		for ci in path:
			dlg.select_choice(int(ci))
		var seen: Dictionary = dlg.get_current_node()
		# A getter read must not consume another repeat-talk line.
		var seen_again: Dictionary = dlg.get_current_node()
		var base_node: Dictionary = tree_res.get_node(idx)
		var expected_text: String = str(PINS[vid])
		if last_band != "":
			expected_text = row.resolved_text(str(ds.get_lore_detail(last_band)))
		elif lore_zone != "":
			expected_text = row.resolved_text(str(ds.get_lore_detail(lore_zone)))
		if next_unwalked != "":
			var seam_visited: Array = seam_zm.visited_place_ids("dialogue_deed_probe") if seam_zm != null else []
			expected_text = row.resolved_text("", str(ds.next_unwalked_hint(seam_visited)))
		if hint_return != "":
			expected_text = row.resolved_text("", "", str(seam_hint_place.get("title", "")), str(ds.get_place_detail(str(seam_hint_place.get("place_id", "")))))
		if str(seen.get("text", "")) != expected_text:
			swap_bad.append("%s text=%s" % [vid, str(seen.get("text", "")).substr(0, 30)])
		if str(seen_again.get("text", "")) != str(seen.get("text", "")):
			swap_bad.append("%s changed between getter reads" % vid)
		if str(seen.get("speaker", "")) != str(base_node.get("speaker", "")):
			swap_bad.append("%s speaker changed" % vid)
		if (seen.get("choices", []) as Array).size() != (base_node.get("choices", []) as Array).size():
			swap_bad.append("%s choices changed" % vid)
		dlg.end_dialogue()
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	if seam_pm != null and seam_pm.has_method("set_local_player"):
		seam_pm.set_local_player(null)
	dlg.set_local_place_override("")
	dlg.set_last_band_override("")
	seam_deed_body.queue_free()
	dlg.reset_talk_memory()
	_check(swap_bad.is_empty(), "every variant swaps its own node line and keeps speaker/choices: %s" % str(swap_bad))

	# Band matches but the named event does not -> base line.
	dlg.set_weather_band_override("storm")
	dlg.set_weather_event_override("fog_mystery")
	dlg.start_dialogue("npc_village_elder", "village_elder_greeting")
	var base_first := str(dlg.get_dialogue("village_elder_greeting").get_node(0).get("text", ""))
	var wrong_event := str(dlg.get_current_node().get("text", ""))
	_check(wrong_event == base_first, "matching band with a mismatched named event keeps the authored line")
	dlg.end_dialogue()
	# Event matches but the band does not -> base line.
	dlg.set_weather_band_override("clear")
	dlg.set_weather_event_override("storm_pack")
	dlg.start_dialogue("npc_village_elder", "village_elder_greeting")
	_check(str(dlg.get_current_node().get("text", "")) == base_first, "matching event with a mismatched band keeps the authored line")
	dlg.end_dialogue()
	# Band-only clear row swaps with no named event.
	dlg.set_weather_band_override("clear")
	dlg.set_weather_event_override("")
	dlg.start_dialogue("npc_merchant_general", "merchant_greeting")
	_check(str(dlg.get_current_node().get("text", "")) == str(PINS["variant_merchant_clear"]), "the band-only clear row swaps without a named event")
	dlg.end_dialogue()
	# Wrong band on another tree keeps that tree's own line.
	dlg.set_weather_band_override("aurora")
	dlg.set_weather_event_override("aurora_window")
	dlg.start_dialogue("npc_blacksmith_village", "blacksmith_village_intro")
	var smith_text := str(dlg.get_current_node().get("text", ""))
	var smith_base := str(dlg.get_dialogue("blacksmith_village_intro").get_node(0).get("text", ""))
	_check(smith_text == smith_base, "a tree with no aurora row keeps its authored line")
	dlg.end_dialogue()
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")

	# --- C. THE LIVE READ ---
	var DriverScript = load("res://entities/ambience_driver.gd")
	var drv = DriverScript.new()
	_check(drv.has_method("current_band"), "AmbienceDriver exposes current_band()")
	_check(drv.has_method("current_state"), "AmbienceDriver exposes current_state()")
	_check(drv.has_method("current_sky_event"), "AmbienceDriver exposes current_sky_event()")
	_check(drv.has_method("current_sky_events"), "AmbienceDriver exposes current_sky_events()")
	_check(drv.has_signal("sky_event_changed"), "AmbienceDriver exposes the sky_event_changed aurora hook")
	_check(str(drv.current_band()) == "", "a fresh driver has no band yet")
	drv._state = {"name": "rain", "wind": 0.55, "aurora": 0.0, "source": "trad"}
	_check(str(drv.current_band()) == "rain", "driver current_band() reads the resolved state name")
	_check(str(drv.current_sky_event()) == "storm_pack", "rain names the storm_pack weather event")
	var copy: Dictionary = drv.current_state()
	copy["name"] = "mutated"
	_check(str(drv.current_band()) == "rain", "current_state() returns a copy")
	drv._state = {"name": "aurora", "wind": 0.25, "aurora": 0.6, "source": "cosmic"}
	_check(str(drv.current_sky_event()) == "aurora_window", "the aurora band names the aurora_window sky event")
	_check(not drv.current_sky_events().has("kp_gate"), "a partial aurora does not name kp_gate")
	drv._state = {"name": "aurora", "wind": 0.25, "aurora": 1.0, "source": "cosmic"}
	_check(drv.current_sky_events().has("kp_gate"), "a full aurora names kp_gate beside aurora_window")
	# Park the driver under the name DialogService looks for, no override set.
	drv._sky_events = []
	drv._sky_event = ""
	drv._state = {"name": "rain", "wind": 0.55, "aurora": 0.0, "source": "trad"}
	drv.name = "AmbienceDriver"
	root.add_child(drv)
	dlg.start_dialogue("npc_village_elder", "village_elder_greeting")
	_check(str(dlg.get_current_node().get("text", "")) == str(PINS["variant_elder_rain"]),
		"DialogService reads the live driver band and event (rain/storm_pack row shown)")
	dlg.end_dialogue()
	drv.queue_free()

	# --- D. THE LIVE ROUTES (T117): bloom_stir from the warm-season rain/storm
	# condition and kp_gate from the AURORA_BAND event layer, both driven
	# through the real _tick resolve path with named log lines.
	var world := Node3D.new()
	world.name = "T117SkyWorld"
	root.add_child(world)
	var player := Node3D.new()
	player.name = "Player"
	world.add_child(player)
	var rec := RecordingEvents.new()
	rec.name = "WeatherEvents"
	world.add_child(rec)
	var live = DriverScript.new()
	live.name = "T117AmbienceDriver"
	world.add_child(live)
	live.day_override = 90.0  # northern midsummer: warm season at lat 45
	live._cosmic = FreshCosmic.new()
	live._last_state_name = "clear"
	var lat45 := 45.0
	player.global_position = Vector3(0.0, 0.0, lat45 / 57.2957795 * SphericalScript.PLANET_RADIUS_METERS)
	live._tick()
	_check(str(live.current_band()) == "storm", "warm-season tempest resolves to the storm band through _tick")
	var warm_events: Array = live.current_sky_events()
	_check(warm_events.has("bloom_stir"), "warm-season storm publishes bloom_stir from the real tick path: %s" % str(warm_events))
	_check(warm_events.has("kp_gate"), "full aurora publishes kp_gate from the AURORA_BAND event layer: %s" % str(warm_events))
	_check(warm_events.has("storm_pack") and warm_events.has("aurora_window"),
		"the warm-season tempest also keeps storm_pack and aurora_window")
	var lines: Array = live.last_announced_lines()
	_check(lines.has(live.sky_event_log_line("bloom_stir")) and lines.has(live.sky_event_log_line("kp_gate")),
		"bloom_stir and kp_gate each announce a named log line: %s" % str(lines))
	_check(rec.events.has("bloom_stir") and rec.events.has("kp_gate"),
		"the driver hands bloom_stir and kp_gate to the WeatherEvents event layer: %s" % str(rec.events))
	# Cold half of the year at the same latitude: no bloom_stir.
	live.day_override = 270.0
	live._tick()
	_check(not live.current_sky_events().has("bloom_stir"),
		"winter storm does not publish bloom_stir (the season condition gates it)")
	live.day_override = 90.0
	live._cosmic.last_kp = 4.0  # active band -> resolved rain, aurora 0.4
	live._tick()
	var rain_events: Array = live.current_sky_events()
	_check(str(live.current_band()) == "rain" and rain_events.has("bloom_stir") and not rain_events.has("kp_gate"),
		"warm-season rain publishes bloom_stir without kp_gate: %s" % str(rain_events))
	world.queue_free()
	# The event layer itself fires kp_gate through the shared cooldown/action path.
	var we_script = load("res://core/services/weather_event_service.gd")
	var we = Node3D.new()
	we.set_script(we_script)
	root.add_child(we)
	var kp_state := {"name": "storm", "wind": 0.85, "aurora": 1.0, "source": "cosmic"}
	_check(we.on_sky_event("kp_gate", kp_state) == true, "WeatherEventService.on_sky_event fires kp_gate at the event layer")
	_check(we.on_sky_event("kp_gate", kp_state) == false, "kp_gate obeys the event layer cooldown")
	if we.has_method("_close_expired_aurora_windows"):
		for mid in we._aurora_open.keys():
			we._aurora_open[mid] = 0
		we._close_expired_aurora_windows()
	we.queue_free()

	# --- E. REPEAT TALK MEMORY (T119): a second talk to the same node picks a
	# different opening row where one exists, and a node whose rows are all used
	# does not repeat a line used in the last few talks.
	dlg.set_weather_band_override("storm")
	dlg.set_weather_event_override("storm_pack")
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_salvor_wreck", "sundered_salvor_talk")
	var mag_first := str(dlg.get_current_node().get("text", ""))
	var mag_read_again := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	dlg.start_dialogue("npc_salvor_wreck", "sundered_salvor_talk")
	var mag_second := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(mag_read_again == mag_first, "a getter read keeps the same line and does not burn a repeat turn")
	_check(mag_first == str(PINS["variant_salvor_storm"]), "the first Mag storm talk opens on the first row")
	_check(mag_second != mag_first and mag_second == str(PINS["variant_salvor_storm_b"]),
		"the second Mag storm talk opens on a different authored row")
	var mag_recent: Array = dlg.recent_talk_rows("sundered_salvor_talk", 0, "Mag")
	_check(mag_recent == ["variant_salvor_storm", "variant_salvor_storm_b"],
		"repeat memory keeps the last rows used at the node: %s" % str(mag_recent))

	# An exhausted opening node with four kp_gate rows: four talks show all four
	# distinct rows, and later talks never repeat a line used in the last 3 talks.
	dlg.set_weather_band_override("aurora")
	dlg.set_weather_event_override("kp_gate")
	dlg.reset_talk_memory()
	var elder_lines: Array = []
	for turn in range(7):
		dlg.start_dialogue("npc_village_elder", "village_elder_greeting")
		elder_lines.append(str(dlg.get_current_node().get("text", "")))
		dlg.end_dialogue()
	var first_four := {}
	for i in range(4):
		first_four[elder_lines[i]] = true
	_check(first_four.size() == 4, "four kp_gate talks show all four Elder gate lines (%d distinct)" % first_four.size())
	_check(elder_lines[0] == str(PINS["variant_elder_kp_gate"])
		and elder_lines[1] == str(PINS["variant_elder_kp_gate_b"])
		and elder_lines[2] == str(PINS["variant_elder_kp_gate_c"])
		and elder_lines[3] == str(PINS["variant_elder_kp_gate_d"]),
		"the kp_gate rows rotate in their authored visit order")
	var repeat_hits: Array = []
	for i in range(4, 7):
		for back in range(1, 4):
			if elder_lines[i] == elder_lines[i - back]:
				repeat_hits.append("turn %d repeats turn %d" % [i, i - back])
	_check(repeat_hits.is_empty(), "the exhausted Elder node avoids lines from the last 3 talks: %s" % str(repeat_hits))
	# Deep Warden rotates its own kp_gate opening rows on the same rule.
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_deep_warden", "deep_warden_greeting")
	var ward_first := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	dlg.start_dialogue("npc_deep_warden", "deep_warden_greeting")
	var ward_second := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(ward_first == str(PINS["variant_deep_warden_kp_gate"])
		and ward_second == str(PINS["variant_deep_warden_kp_gate_b"]),
		"the Deep Warden kp_gate opening rotates on the second talk")
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.reset_talk_memory()

	# --- F. THE HERALD KNOWS THE DEED (T120): seal a deed through the real
	# housing door, read the Herald's changed line, then prove loss falls back
	# to the plain greeting and relocation follows the new plot.
	dlg.set_weather_band_override("clear")
	dlg.set_weather_event_override("")
	var deed_pm = root.get_node_or_null("PlayerManager")
	var herald_body := DeedBody.new()
	herald_body.entity_id = "herald_deed_owner"
	herald_body.display_name = "Deed Holder"
	herald_body.name = "HeraldDeedBody"
	root.add_child(herald_body)
	var Svc = load("res://core/services/housing_service.gd")
	var house_svc = Svc.new()
	house_svc.name = "HeraldDeedHousingSvc"
	root.add_child(house_svc)
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	house_svc.clear_test_state()
	house_svc._ensure_catalog()
	if deed_pm != null and deed_pm.has_method("set_local_player"):
		deed_pm.set_local_player(herald_body)
	var herald_base := str(dlg.get_dialogue("concord_herald_intro").get_node(0).get("text", ""))
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	var herald_none := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(herald_none == herald_base, "the Herald gives the plain greeting while no deed is held")
	herald_body.gold = 9000
	var bought_hearth: Dictionary = house_svc.buy_plot(herald_body, "plot_hearthstone_meadow")
	_check(bool(bought_hearth.get("ok", false)), "the housing door seals the Hearthstone Meadow deed")
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	var herald_hearth := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(herald_hearth == str(PINS["variant_herald_deed_hearthstone"]) and herald_hearth != herald_base,
		"the Herald's line changes after the Hearthstone Meadow deed is sealed")
	# T123: the Herald's deeper answers (nodes 1 and 2) also react to the held deed.
	var herald_deep_base_1 := str(dlg.get_dialogue("concord_herald_intro").get_node(1).get("text", ""))
	var herald_deep_base_2 := str(dlg.get_dialogue("concord_herald_intro").get_node(2).get("text", ""))
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(0)
	var herald_deep_1 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(1)
	var herald_deep_2 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(herald_deep_1 == str(PINS["variant_herald_deed_hearthstone_n1"]) and herald_deep_1 != herald_deep_base_1,
		"the Herald's first deep answer changes on the Hearthstone Meadow deed")
	_check(herald_deep_2 == str(PINS["variant_herald_deed_hearthstone_n2"]) and herald_deep_2 != herald_deep_base_2,
		"the Herald's second deep answer changes on the Hearthstone Meadow deed")
	# Lost deed: remove it from the durable deed book the housing work uses.
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	var herald_lost := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(herald_lost == herald_base, "the Herald falls back to the plain greeting when the deed is gone")
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(0)
	var herald_deep_lost_1 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(1)
	var herald_deep_lost_2 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(herald_deep_lost_1 == herald_deep_base_1 and herald_deep_lost_2 == herald_deep_base_2,
		"the Herald's deep answers fall back to their authored lines when the deed is gone")
	# Relocated deed: a fresh sale for another plot writes the new deed.
	house_svc.clear_test_state()
	house_svc._ensure_catalog()
	herald_body.gold = 9000
	var bought_salt: Dictionary = house_svc.buy_plot(herald_body, "plot_saltwind_shelf")
	_check(bool(bought_salt.get("ok", false)), "the housing door seals a relocated Saltwind Shelf deed")
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	var herald_salt := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(herald_salt == str(PINS["variant_herald_deed_saltwind"])
		and herald_salt != herald_hearth and herald_salt != herald_base,
		"the Herald's line follows the deed when it moves to Saltwind Shelf")
	dlg.reset_talk_memory()
	dlg.start_dialogue("npc_concord_herald", "concord_herald_intro")
	dlg.select_choice(0)
	var herald_deep_salt_1 := str(dlg.get_current_node().get("text", ""))
	dlg.end_dialogue()
	_check(herald_deep_salt_1 == str(PINS["variant_herald_deed_saltwind_n1"])
		and herald_deep_salt_1 != herald_deep_1,
		"the Herald's deep answer follows the deed when it moves to Saltwind Shelf")
	StoreProbe.of(HOUSING_SVC).set_kv("housing:owned", {})
	if deed_pm != null and deed_pm.has_method("set_local_player"):
		deed_pm.set_local_player(null)
	house_svc.queue_free()
	herald_body.queue_free()
	dlg.set_weather_band_override("")
	dlg.set_weather_event_override("")
	dlg.reset_talk_memory()

	_finish()


func _finish() -> void:
	print("--- DIALOGUE WEATHER VARIANTS: %d passed, %d failed ---" % [_pass, _fail])
	quit(0 if _fail == 0 else 1)
