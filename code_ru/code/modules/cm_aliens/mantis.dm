#define MANTIS_MAX_STACKS 3
#define MANTIS_DECAY_INTERVAL (4 SECONDS)
#define MANTIS_ICON 'code_ru/icons/effects/mantis.dmi'

/obj/effect/xenomorph/xeno_telegraph/mantis
	icon = MANTIS_ICON
	layer = ABOVE_MOB_LAYER

/obj/effect/xenomorph/xeno_telegraph/mantis/New(loc, state, duration = 0.5 SECONDS)
	icon_state = state
	..(loc, duration)

#define TRAIT_MANTIS_GRIP "mantis_grip"
#define TRAIT_MANTIS_HELD "mantis_held"

/datum/xeno_strain/mantis
	name = RAVAGER_MANTIS
	icon_state_prefix = "Mantis"
	summary = "Trap prey between our blades, counter close attacks and disable specific body parts."
	description = "Torn Tendons: at two cuts, firing with an injured arm worsens bleeding and running on a wounded leg causes pain. Only abilities add cuts. Each body part loses one cut every 4 seconds without a new hit. Bandaging clears cuts. Target the exact body part for Dismember. We lose Charge, Empower and Scissor Cut, 15% base health and slash damage, 5 armor and 25% base vehicle damage. We move 5% faster."
	flavor_description = "Catch the limb between our blades. Let them see the cut coming."
	health_mod = -round(/datum/caste_datum/ravager::max_health * 0.15)
	armor_mod = -5
	damage_mod = -round(/datum/caste_datum/ravager::melee_damage_lower * 0.15)
	behavior_delegate_type = /datum/behavior_delegate/ravager_mantis
	actions_to_remove = list(
		/datum/action/xeno_action/activable/pounce/charge,
		/datum/action/xeno_action/onclick/empower,
		/datum/action/xeno_action/activable/scissor_cut,
	)
	actions_to_add = list(
		/datum/action/xeno_action/activable/mantis_grip,
		/datum/action/xeno_action/onclick/mantis_counter,
		/datum/action/xeno_action/activable/mantis_dismember,
		/datum/action/xeno_action/activable/mantis_guillotine,
	)

/mob/living/carbon/xenomorph/ravager/get_strain_icon()
	if(istype(strain, /datum/xeno_strain/mantis) && HAS_TRAIT(src, TRAIT_XENONID))
		return "Normal"
	return ..()

/datum/xeno_strain/mantis/get_preview_portrait(mob/living/carbon/xenomorph/xeno)
	if(HAS_TRAIT(xeno, TRAIT_XENONID))
		return icon(xeno.icon_xenonid, "Normal Ravager Running", SOUTH, 1)
	return ..()

/mob/living/carbon/xenomorph/ravager/recalculate_damage()
	. = ..()
	if(istype(strain, /datum/xeno_strain/mantis))
		// The shared slash modifier has already been applied to vehicle damage.
		melee_vehicle_damage -= (caste.melee_vehicle_damage * 0.25 + strain.damage_mod) * (hive ? hive.hive_stat_modifier_multiplier["damage"] : 1)

/datum/behavior_delegate/ravager_mantis
	name = "Mantis"
	/// Each Mantis tracks only its own cuts. Keys are the actual limb objects.
	var/list/cuts = list()
	var/datum/mantis_stance/stance

/datum/behavior_delegate/ravager_mantis/add_to_xeno()
	RegisterSignal(bound_xeno, COMSIG_XENO_MOVEMENT_DELAY, PROC_REF(on_move_delay))
	RegisterSignal(bound_xeno, list(COMSIG_MOB_LOGOUT, COMSIG_MOB_DEATH), PROC_REF(clear_cuts))

/datum/behavior_delegate/ravager_mantis/remove_from_xeno()
	qdel(stance)
	if(bound_xeno)
		UnregisterSignal(bound_xeno, list(COMSIG_XENO_MOVEMENT_DELAY, COMSIG_MOB_LOGOUT, COMSIG_MOB_DEATH))
	clear_cuts()

/datum/behavior_delegate/ravager_mantis/proc/on_move_delay(mob/source, list/delays)
	SIGNAL_HANDLER
	delays["speed"] /= 1.05
	if(istype(stance, /datum/mantis_stance/grip))
		delays["speed"] *= 1.5

/datum/behavior_delegate/ravager_mantis/proc/clear_cuts()
	SIGNAL_HANDLER
	for(var/obj/limb/limb as anything in cuts.Copy())
		qdel(cuts[limb])

/datum/behavior_delegate/ravager_mantis/proc/mark(mob/living/carbon/human/prey, obj/limb/limb)
	if(prey.stat == DEAD || !valid_limb(prey, limb))
		return
	var/datum/mantis_cut/cut = cuts[limb]
	if(!cut)
		cut = new(src, limb)
		cuts[limb] = cut
	cut.deepen()

/datum/mantis_cut
	var/datum/behavior_delegate/ravager_mantis/hunter
	var/obj/limb/limb
	var/stacks = 0
	var/next_penalty = 0
	var/image/indicator
	var/client/viewer
	var/expiry = TIMER_ID_NULL

/datum/mantis_cut/New(datum/behavior_delegate/ravager_mantis/hunter, obj/limb/limb)
	. = ..()
	src.hunter = hunter
	src.limb = limb
	RegisterSignal(limb, COMSIG_LIMB_STOP_BLEEDING, PROC_REF(on_bleeding_stopped))
	RegisterSignal(limb, COMSIG_PARENT_QDELETING, PROC_REF(clear))
	RegisterSignal(limb.owner, list(COMSIG_MOB_DEATH, COMSIG_PARENT_QDELETING), PROC_REF(clear))
	if(limb.body_part & (BODY_FLAG_ARMS|BODY_FLAG_HANDS))
		RegisterSignal(limb.owner, COMSIG_MOB_FIRED_GUN, PROC_REF(on_shot))
	else if(limb.body_part & (BODY_FLAG_LEGS|BODY_FLAG_FEET))
		RegisterSignal(limb.owner, COMSIG_MOVABLE_MOVED, PROC_REF(on_step))
	viewer = hunter.bound_xeno.client
	indicator = image(loc = limb.owner, layer = ABOVE_MOB_LAYER)
	indicator.appearance_flags = RESET_COLOR|RESET_TRANSFORM|KEEP_APART
	indicator.maptext_width = 64
	indicator.maptext_x = -16
	var/list/occupied = list()
	for(var/obj/limb/other as anything in hunter.cuts)
		if(other.owner == limb.owner)
			var/datum/mantis_cut/other_cut = hunter.cuts[other]
			occupied += other_cut.indicator.maptext_y
	indicator.maptext_y = 32
	while(indicator.maptext_y in occupied)
		indicator.maptext_y += 11
	if(viewer)
		viewer.images += indicator

/datum/mantis_cut/proc/on_bleeding_stopped(obj/limb/source, external)
	SIGNAL_HANDLER
	if(external)
		clear()

/datum/mantis_cut/proc/clear()
	SIGNAL_HANDLER
	qdel(src)

/datum/mantis_cut/Destroy()
	if(expiry != TIMER_ID_NULL)
		deltimer(expiry)
	if(viewer)
		viewer.images -= indicator
	hunter.cuts -= limb
	if(limb.owner)
		UnregisterSignal(limb.owner, list(COMSIG_MOB_DEATH, COMSIG_PARENT_QDELETING))
	UnregisterSignal(limb, list(COMSIG_LIMB_STOP_BLEEDING, COMSIG_PARENT_QDELETING))
	indicator = null
	viewer = null
	hunter = null
	limb = null
	return ..()

/datum/mantis_cut/proc/update_indicator()
	var/tint = stacks == MANTIS_MAX_STACKS ? "#ff6552" : "#ffda99"
	indicator.maptext = MAPTEXT("<center><font color='[tint]'>[limb.display_name] [stacks]/3</font></center>")

/datum/mantis_cut/proc/decay()
	expiry = TIMER_ID_NULL
	if(--stacks <= 0)
		qdel(src)
		return
	update_indicator()
	expiry = addtimer(CALLBACK(src, PROC_REF(decay)), MANTIS_DECAY_INTERVAL, TIMER_STOPPABLE)

/datum/mantis_cut/proc/deepen()
	if(expiry != TIMER_ID_NULL)
		deltimer(expiry)
	expiry = addtimer(CALLBACK(src, PROC_REF(decay)), MANTIS_DECAY_INTERVAL, TIMER_STOPPABLE)
	if(stacks >= MANTIS_MAX_STACKS)
		return
	stacks++
	update_indicator()
	var/mob/living/carbon/human/prey = limb.owner
	if(stacks == 1)
		limb.add_bleeding(damage_amount = 5)
	else if(stacks == 2)
		if(limb.body_part & (BODY_FLAG_ARMS|BODY_FLAG_HANDS))
			to_chat(prey, SPAN_DANGER("Firing with your injured [limb.display_name] will worsen the bleeding!"))
		else if(limb.body_part & (BODY_FLAG_LEGS|BODY_FLAG_FEET))
			to_chat(prey, SPAN_DANGER("Running on your injured [limb.display_name] will hurt!"))
	else
		to_chat(prey, SPAN_DANGER("Your [limb.display_name] is deeply cut! Bandage it or get away!"))

/datum/behavior_delegate/ravager_mantis/proc/ready()
	return !QDELETED(bound_xeno) && bound_xeno.behavior_delegate == src && bound_xeno.check_state() && !bound_xeno.action_busy && !bound_xeno.claw_restrained() && !HAS_TRAIT(bound_xeno, TRAIT_DAZED)

/datum/behavior_delegate/ravager_mantis/proc/can_reach(mob/living/carbon/human/prey)
	if(!istype(prey) || QDELETED(prey) || prey.stat == DEAD || !isturf(prey.loc) || !isturf(bound_xeno.loc) || prey.z != bound_xeno.z)
		return FALSE
	if(get_dist(bound_xeno, prey) > 1 || bound_xeno.can_not_harm(prey) || HAS_TRAIT(prey, TRAIT_NESTED))
		return FALSE
	return bound_xeno.Adjacent(prey)

/datum/behavior_delegate/ravager_mantis/proc/strike(mob/living/carbon/human/prey, zone, damage, effect_state, count = 1)
	var/obj/limb/limb = prey.get_limb(zone)
	if(!limb || limb.status & LIMB_DESTROYED)
		return FALSE
	bound_xeno.animation_attack_on(prey)
	new /obj/effect/xenomorph/xeno_telegraph/mantis(get_turf(prey), effect_state)
	playsound(prey, bound_xeno.slash_sound, 25, TRUE)
	prey.last_damage_data = create_cause_data(RAVAGER_MANTIS, bound_xeno)
	log_attack("[key_name(bound_xeno)] cut [key_name(prey)]'s [limb.display_name] with Mantis blades.")
	var/previous_damage = prey.life_damage_taken_total
	prey.apply_armoured_damage(damage, ARMOR_MELEE, BRUTE, zone)
	if(!QDELETED(prey) && prey.life_damage_taken_total > previous_damage)
		for(var/index in 1 to count)
			mark(prey, limb)
		return TRUE
	return FALSE

/datum/behavior_delegate/ravager_mantis/proc/valid_limb(mob/living/carbon/human/prey, obj/limb/limb)
	if(QDELETED(limb) || limb.owner != prey || prey.status_flags & (XENO_HOST|NO_PERMANENT_DAMAGE) || iszombie(prey))
		return FALSE
	return (limb.body_part & (BODY_FLAG_ARMS|BODY_FLAG_LEGS|BODY_FLAG_HANDS|BODY_FLAG_FEET|BODY_FLAG_CHEST|BODY_FLAG_HEAD)) && !(limb.status & (LIMB_DESTROYED|LIMB_ROBOT|LIMB_SYNTHSKIN))

/obj/limb/hand/is_usable()
	return !HAS_TRAIT(src, TRAIT_MANTIS_GRIP) && ..()

/mob/living/carbon/human/set_movement_intent(new_intent)
	if(new_intent == MOVE_INTENT_RUN && HAS_TRAIT(src, TRAIT_MANTIS_GRIP))
		return
	return ..()

/obj/limb/chest
	var/mantis_breach_until = 0

/datum/behavior_delegate/ravager_mantis/on_update_icons()
	if(!stance || bound_xeno.stat || bound_xeno.body_position != STANDING_UP || HAS_TRAIT(bound_xeno, TRAIT_XENONID))
		return FALSE
	bound_xeno.icon_state = "Mantis Ravager [stance.pose]"
	return TRUE

/datum/mantis_cut/proc/on_shot(mob/living/carbon/human/prey, obj/item/gun)
	SIGNAL_HANDLER
	if(stacks < 2 || world.time < next_penalty || QDELETED(gun))
		return
	var/obj/item/held = (limb.body_part & (BODY_FLAG_ARM_LEFT|BODY_FLAG_HAND_LEFT)) ? prey.l_hand : prey.r_hand
	if(held != gun && (!(gun.flags_item & WIELDED) || (prey.l_hand != gun && prey.r_hand != gun)))
		return
	next_penalty = world.time + 1 SECONDS
	limb.add_bleeding(damage_amount = 3)
	new /obj/effect/xenomorph/xeno_telegraph/mantis(get_turf(prey), "tendon")

/datum/mantis_cut/proc/on_step(mob/living/carbon/human/prey, atom/old_loc, direction, forced)
	SIGNAL_HANDLER
	if(stacks < 2 || forced || !prey.move_intentionally || prey.m_intent != MOVE_INTENT_RUN || world.time < next_penalty)
		return
	next_penalty = world.time + 1 SECONDS
	prey.pain.apply_pain(5, BRUTE)
	new /obj/effect/xenomorph/xeno_telegraph/mantis(get_turf(prey), "tendon")

/datum/mantis_stance
	var/datum/behavior_delegate/ravager_mantis/hunter
	var/mob/living/carbon/xenomorph/xeno
	var/pose
	var/duration

/datum/mantis_stance/New(datum/behavior_delegate/ravager_mantis/hunter)
	. = ..()
	src.hunter = hunter
	xeno = hunter.bound_xeno
	hunter.stance = src
	RegisterSignal(xeno, list(COMSIG_MOB_DEATH, COMSIG_MOB_LOGOUT, COMSIG_LIVING_SET_BODY_POSITION, COMSIG_PARENT_QDELETING), PROC_REF(stop))
	xeno.update_icons()
	addtimer(CALLBACK(src, PROC_REF(stop)), duration)

/datum/mantis_stance/proc/stop()
	SIGNAL_HANDLER
	qdel(src)

/datum/mantis_stance/Destroy()
	if(hunter?.stance == src)
		hunter.stance = null
		if(!QDELETED(xeno))
			xeno.update_icons()
	hunter = null
	xeno = null
	return ..()

/datum/action/xeno_action/activable/mantis_grip
	name = "Death Grip"
	ability_description = "Clamp the selected body part in melee. Disable a hand, force walking or blur vision. Gain one cut each second. Resist, separation or 60 damage breaks the grip. We move more slowly while gripping."
	ability_stats_type = /datum/xeno_ability_stats/mantis_grip
	icon_file = MANTIS_ICON
	action_icon_state = "mantis_grip"
	ability_primacy = XENO_PRIMARY_ACTION_1
	macro_path = /datum/action/xeno_action/verb/verb_mantis_grip
	xeno_cooldown = 16 SECONDS

XENO_ABILITY_STATS(mantis_grip, datum/action/xeno_action/activable/mantis_grip)
	return list(XENO_STAT_VALUE("Grip duration", /datum/mantis_stance/grip::duration * 0.1, null, "s."), XENO_STAT_VALUE("Damage per second", /datum/mantis_stance/grip::damage, "brute", "."))

/datum/action/xeno_action/activable/mantis_grip/use_ability(atom/target)
	var/mob/living/carbon/xenomorph/xeno = owner
	XENO_ACTION_CHECK(xeno)
	var/datum/behavior_delegate/ravager_mantis/hunter = xeno.behavior_delegate
	if(!istype(hunter) || hunter.stance || !hunter.ready() || !hunter.can_reach(target))
		return FALSE
	var/mob/living/carbon/human/prey = target
	var/obj/limb/limb = prey.get_limb(xeno.zone_selected)
	if(!hunter.valid_limb(prey, limb) || HAS_TRAIT(prey, TRAIT_MANTIS_HELD))
		return FALSE
	apply_cooldown()
	xeno.setDir(get_dir(xeno, prey))
	new /datum/mantis_stance/grip(hunter, prey, limb)
	return ..()

/datum/mantis_stance/grip
	pose = "Grip"
	duration = 3.2 SECONDS
	var/damage = 10
	var/damage_taken = 0
	var/mob/living/carbon/human/prey
	var/obj/limb/limb
	var/obj/limb/blocked_hand
	var/gripped_leg = FALSE

/datum/mantis_stance/grip/New(datum/behavior_delegate/ravager_mantis/hunter, mob/living/carbon/human/prey, obj/limb/limb)
	. = ..(hunter)
	src.prey = prey
	src.limb = limb
	ADD_TRAIT(prey, TRAIT_MANTIS_HELD, REF(src))
	RegisterSignal(prey, list(COMSIG_MOB_RESISTED, COMSIG_MOB_DEATH, COMSIG_PARENT_QDELETING), PROC_REF(stop))
	RegisterSignal(prey, COMSIG_MOVABLE_MOVED, PROC_REF(check_distance))
	RegisterSignal(xeno, COMSIG_MOVABLE_MOVED, PROC_REF(check_distance))
	RegisterSignal(xeno, COMSIG_MOB_TAKE_DAMAGE, PROC_REF(on_damage))
	xeno.recalculate_move_delay = TRUE
	if(limb.body_part & (BODY_FLAG_ARMS|BODY_FLAG_HANDS))
		var/left = limb.body_part & (BODY_FLAG_ARM_LEFT|BODY_FLAG_HAND_LEFT)
		blocked_hand = prey.get_limb(left ? "l_hand" : "r_hand")
		if(blocked_hand)
			ADD_TRAIT(blocked_hand, TRAIT_MANTIS_GRIP, REF(src))
		var/obj/item/held = left ? prey.l_hand : prey.r_hand
		var/obj/item/other = left ? prey.r_hand : prey.l_hand
		if(istype(held, /obj/item/weapon/twohanded/offhand))
			other?.unwield(prey)
		else if(held)
			prey.drop_inv_item_on_ground(held)
	else if(limb.body_part & (BODY_FLAG_LEGS|BODY_FLAG_FEET))
		gripped_leg = TRUE
		prey.mantis_force_walk("grip")
	else if(limb.body_part & BODY_FLAG_HEAD)
		prey.EyeBlur(6)
	prey.visible_message(SPAN_DANGER("[xeno] clamps its blades around [prey]'s [limb.display_name]!"), SPAN_DANGER("Blades close around your [limb.display_name]! Resist or move away!"))
	new /obj/effect/xenomorph/xeno_telegraph/mantis(get_turf(prey), "clamp")
	for(var/tick in 1 to MANTIS_MAX_STACKS)
		addtimer(CALLBACK(src, PROC_REF(squeeze)), tick SECONDS)

/datum/mantis_stance/grip/proc/check_distance()
	SIGNAL_HANDLER
	if(!hunter.can_reach(prey))
		stop()

/datum/mantis_stance/grip/proc/squeeze()
	if(!hunter.ready() || !hunter.can_reach(prey) || !hunter.valid_limb(prey, limb))
		stop()
		return
	hunter.strike(prey, limb.name, damage, "clamp")

/datum/mantis_stance/grip/proc/on_damage(mob/source, list/damage_data)
	SIGNAL_HANDLER
	damage_taken += max(0, damage_data["damage"])
	if(damage_taken >= 60)
		stop()

/datum/mantis_stance/grip/Destroy()
	if(!QDELETED(blocked_hand))
		REMOVE_TRAIT(blocked_hand, TRAIT_MANTIS_GRIP, REF(src))
	if(!QDELETED(prey))
		REMOVE_TRAIT(prey, TRAIT_MANTIS_HELD, REF(src))
		if(gripped_leg)
			prey.mantis_restore_walk("grip")
	if(!QDELETED(xeno))
		xeno.recalculate_move_delay = TRUE
	prey = null
	limb = null
	blocked_hand = null
	return ..()

/datum/action/xeno_action/onclick/mantis_counter
	name = "Counterstrike"
	ability_description = "Guard the front for 1.5 seconds, reducing incoming ballistic damage by 50%. Parry the first adjacent weapon strike or retaliate against a close shooter, cutting the attacking arm twice."
	ability_stats_type = /datum/xeno_ability_stats/mantis_counter
	icon_file = MANTIS_ICON
	action_icon_state = "mantis_counter"
	ability_primacy = XENO_PRIMARY_ACTION_2
	macro_path = /datum/action/xeno_action/verb/verb_mantis_counter
	xeno_cooldown = 12 SECONDS

XENO_ABILITY_STATS(mantis_counter, datum/action/xeno_action/onclick/mantis_counter)
	return list(XENO_STAT_VALUE("Guard duration", /datum/mantis_stance/counter::duration * 0.1, null, "s."), XENO_STAT_VALUE("Counter damage", /datum/mantis_stance/counter::damage, "brute", "."))

/datum/action/xeno_action/onclick/mantis_counter/use_ability(atom/target)
	var/mob/living/carbon/xenomorph/xeno = owner
	XENO_ACTION_CHECK(xeno)
	var/datum/behavior_delegate/ravager_mantis/hunter = xeno.behavior_delegate
	if(!istype(hunter) || hunter.stance || !hunter.ready())
		return FALSE
	apply_cooldown()
	new /datum/mantis_stance/counter(hunter)
	return ..()

/datum/mantis_stance/counter
	pose = "Guard"
	duration = 1.5 SECONDS
	var/damage = 25
	var/countered = FALSE

/datum/mantis_stance/counter/New(datum/behavior_delegate/ravager_mantis/hunter)
	. = ..()
	RegisterSignal(xeno, COMSIG_XENO_PRE_CALCULATE_ARMOURED_DAMAGE_PROJECTILE, PROC_REF(on_bullet))
	RegisterSignal(xeno, COMSIG_ITEM_ATTEMPT_ATTACK, PROC_REF(on_melee))
	xeno.visible_message(SPAN_DANGER("[xeno] crosses its blades in a defensive stance!"))
	new /obj/effect/xenomorph/xeno_telegraph/mantis(get_turf(xeno), "guard")

/datum/mantis_stance/counter/proc/on_bullet(mob/source, list/data)
	SIGNAL_HANDLER
	var/obj/projectile/bullet = data["projectile"]
	var/mob/living/carbon/human/shooter = bullet?.firer
	var/close = istype(shooter) && hunter.can_reach(shooter)
	var/incoming = close ? get_dir(xeno, shooter) : REVERSE_DIR(data["direction"])
	if(!(xeno.dir & incoming) || !hunter.ready() || data["damage"] <= 0)
		return
	data["damage"] *= 0.5
	if(close)
		retaliate(shooter, bullet.shot_from)

/datum/mantis_stance/counter/proc/on_melee(mob/source, mob/living/carbon/human/attacker, obj/item/weapon)
	SIGNAL_HANDLER
	if(!istype(attacker) || attacker.a_intent == INTENT_HELP || !attacker.melee_allowed || weapon.force <= 0)
		return
	if(!(xeno.dir & get_dir(xeno, attacker)) || !hunter.ready() || !hunter.can_reach(attacker))
		return
	if(retaliate(attacker, weapon))
		return COMPONENT_CANCEL_ATTACK

/datum/mantis_stance/counter/proc/retaliate(mob/living/carbon/human/prey, atom/weapon)
	if(countered)
		return FALSE
	countered = TRUE
	var/left = weapon && (weapon == prey.l_hand || weapon == prey.r_hand) ? weapon == prey.l_hand : prey.hand
	hunter.strike(prey, left ? "l_arm" : "r_arm", damage, "riposte", 2)
	return TRUE

/datum/action/xeno_action/activable/mantis_guillotine
	name = "Guillotine"
	ability_description = "Open our blades across three tiles in front of us. After 0.6 seconds, the first enemy in the line triggers a sweep against all enemies there. Inflicts two leg cuts and forces walking for 2 seconds. Moving cancels the stance."
	ability_stats_type = /datum/xeno_ability_stats/mantis_guillotine
	icon_file = MANTIS_ICON
	action_icon_state = "mantis_guillotine"
	ability_primacy = XENO_PRIMARY_ACTION_4
	macro_path = /datum/action/xeno_action/verb/verb_mantis_guillotine
	xeno_cooldown = 24 SECONDS

XENO_ABILITY_STATS(mantis_guillotine, datum/action/xeno_action/activable/mantis_guillotine)
	return list(XENO_STAT_VALUE("Stance duration", /datum/mantis_stance/guillotine::duration * 0.1, null, "s."), XENO_STAT_VALUE("Sweep damage", /datum/mantis_stance/guillotine::damage, "brute", "."))

/datum/action/xeno_action/activable/mantis_guillotine/use_ability(atom/target)
	var/mob/living/carbon/xenomorph/xeno = owner
	XENO_ACTION_CHECK(xeno)
	var/datum/behavior_delegate/ravager_mantis/hunter = xeno.behavior_delegate
	if(!istype(hunter) || hunter.stance || !hunter.ready() || !isturf(xeno.loc) || !target || target.z != xeno.z)
		return FALSE
	var/facing = get_cardinal_dir(xeno, target)
	var/turf/center = get_step(xeno, facing)
	if(!facing || !center || center.density || !center.Adjacent(xeno))
		return FALSE
	apply_cooldown()
	xeno.setDir(facing)
	new /datum/mantis_stance/guillotine(hunter, center, facing)
	return ..()

/datum/mantis_stance/guillotine
	pose = "Open"
	duration = 4 SECONDS
	var/damage = 25
	var/list/zones = list()
	var/zone
	var/triggered = FALSE

/datum/mantis_stance/guillotine/New(datum/behavior_delegate/ravager_mantis/hunter, turf/center, facing)
	. = ..(hunter)
	zone = xeno.zone_selected in list("l_leg", "r_leg", "l_foot", "r_foot") ? xeno.zone_selected : "r_leg"
	RegisterSignal(xeno, COMSIG_MOVABLE_MOVED, PROC_REF(stop))
	for(var/turf/tile in list(center, get_step(center, turn(facing, 90)), get_step(center, turn(facing, -90))))
		if(tile.density || !tile.Adjacent(xeno))
			continue
		zones[tile] = new /obj/effect/xenomorph/xeno_telegraph/mantis(tile, "warning", duration)
	xeno.visible_message(SPAN_DANGER("[xeno] spreads its blades wide! Stay out of reach!"))
	addtimer(CALLBACK(src, PROC_REF(arm)), 0.6 SECONDS)

/datum/mantis_stance/guillotine/proc/arm()
	for(var/turf/tile as anything in zones)
		RegisterSignal(tile, COMSIG_TURF_ENTERED, PROC_REF(on_enter))
	sweep()

/datum/mantis_stance/guillotine/proc/on_enter(turf/tile, atom/movable/entrant)
	SIGNAL_HANDLER
	if(ishuman(entrant))
		sweep()

/datum/mantis_stance/guillotine/proc/sweep()
	if(triggered || !hunter.ready())
		return
	for(var/turf/tile as anything in zones)
		for(var/mob/living/carbon/human/prey in tile)
			if(!hunter.can_reach(prey))
				continue
			triggered = TRUE
			if(hunter.strike(prey, zone, damage, "sweep", 2) && !QDELETED(prey) && prey.stat != DEAD)
				prey.mantis_hobble()
	if(triggered)
		stop()

/datum/mantis_stance/guillotine/Destroy()
	for(var/turf/tile as anything in zones)
		qdel(zones[tile])
	zones = null
	return ..()

/mob/living/carbon/human
	var/mantis_old_intent

/mob/living/carbon/human/proc/mantis_hobble()
	mantis_force_walk("guillotine")
	addtimer(CALLBACK(src, PROC_REF(mantis_restore_walk), "guillotine"), 2 SECONDS, TIMER_UNIQUE|TIMER_OVERRIDE)

/mob/living/carbon/human/proc/mantis_force_walk(source)
	if(!HAS_TRAIT(src, TRAIT_MANTIS_GRIP))
		mantis_old_intent = m_intent
	ADD_TRAIT(src, TRAIT_MANTIS_GRIP, source)
	set_movement_intent(MOVE_INTENT_WALK)

/mob/living/carbon/human/proc/mantis_restore_walk(source)
	REMOVE_TRAIT(src, TRAIT_MANTIS_GRIP, source)
	if(!HAS_TRAIT(src, TRAIT_MANTIS_GRIP) && !legcuffed)
		set_movement_intent(mantis_old_intent)


/datum/action/xeno_action/activable/mantis_dismember
	name = "Dismember"
	ability_description = "Spend cuts on the selected body part. One wounds, two fracture a limb or wound the torso or head. Three sever a limb, halve chest armor for 10 seconds or tear off headgear and wound the head. Hands and feet take 1 second, other finishers take 2. Stay still and keep the same target."
	ability_stats_type = /datum/xeno_ability_stats/mantis_dismember
	icon_file = MANTIS_ICON
	action_icon_state = "mantis_sever"
	ability_primacy = XENO_PRIMARY_ACTION_3
	macro_path = /datum/action/xeno_action/verb/verb_mantis_dismember
	xeno_cooldown = 35 SECONDS
	var/base_damage = 20
	var/sever_time = 2 SECONDS
	var/interrupted_cooldown = 12 SECONDS

XENO_ABILITY_STATS(mantis_dismember, datum/action/xeno_action/activable/mantis_dismember)
	return list(
		XENO_STAT_BRUTE(base_damage, "Single mark damage"),
		XENO_STAT_DURATION(sever_time, "Time to sever"),
		XENO_STAT_DURATION(interrupted_cooldown, "Cooldown on interruption"),
	)

/datum/action/xeno_action/activable/mantis_dismember/use_ability(atom/target)
	var/mob/living/carbon/xenomorph/xeno = owner
	XENO_ACTION_CHECK(xeno)
	var/datum/behavior_delegate/ravager_mantis/hunter = xeno.behavior_delegate
	if(!istype(hunter) || hunter.stance || !hunter.ready() || !hunter.can_reach(target))
		return FALSE
	var/mob/living/carbon/human/prey = target
	var/obj/limb/limb = prey.get_limb(xeno.zone_selected)
	var/datum/mantis_cut/cut = limb ? hunter.cuts[limb] : null
	if(!cut || !hunter.valid_limb(prey, limb))
		to_chat(xeno, SPAN_XENOWARNING("Target a lacerated limb!"))
		return FALSE
	var/count = cut.stacks
	if(count == MANTIS_MAX_STACKS)
		xeno.visible_message(SPAN_DANGER("[xeno] closes its blades around [prey]'s [limb.display_name]!"))
		apply_cooldown_override(interrupted_cooldown)
		var/delay = (limb.body_part & (BODY_FLAG_HANDS|BODY_FLAG_FEET)) ? 1 SECONDS : sever_time
		var/obj/effect/xenomorph/xeno_telegraph/mantis/warning = new(get_turf(prey), "warning", delay)
		var/completed = do_after(xeno, delay, INTERRUPT_ALL|INTERRUPT_DIFF_SELECT_ZONE, BUSY_ICON_HOSTILE, prey, INTERRUPT_MOVED)
		qdel(warning)
		if(!completed)
			return FALSE
		if(QDELETED(src) || QDELETED(hunter) || QDELETED(xeno) || xeno != owner || QDELETED(cut) || !hunter.ready() || !hunter.can_reach(prey))
			return FALSE
		if(!hunter.valid_limb(prey, limb) || cut.stacks != count || hunter.cuts[limb] != cut || prey.get_limb(xeno.zone_selected) != limb)
			return FALSE
	qdel(cut)
	apply_cooldown_override(xeno_cooldown)
	xeno.animation_attack_on(prey)
	new /obj/effect/xenomorph/xeno_telegraph/mantis(get_turf(prey), "sever_hit")
	prey.last_damage_data = create_cause_data(RAVAGER_MANTIS, xeno)
	log_attack("[key_name(xeno)] used Dismember ([count]/3) on [key_name(prey)]'s [limb.display_name].")
	if(count == 1 || (count == 2 && (limb.body_part & (BODY_FLAG_CHEST|BODY_FLAG_HEAD))))
		prey.apply_damage(base_damage * count, BRUTE, limb, sharp = TRUE, edge = TRUE, no_limb_loss = TRUE)
	else if(count == 2)
		limb.fracture(100)
	else if(istype(limb, /obj/limb/chest))
		var/obj/limb/chest/chest = limb
		chest.mantis_breach_until = world.time + 10 SECONDS
		prey.visible_message(SPAN_DANGER("[xeno] splits open [prey]'s chest protection!"))
	else if(limb.body_part & BODY_FLAG_HEAD)
		if(prey.head)
			prey.drop_inv_item_on_ground(prey.head)
		prey.apply_damage(base_damage * 2, BRUTE, limb, sharp = TRUE, edge = TRUE, no_limb_loss = TRUE)
	else
		xeno.visible_message(SPAN_DANGER("[xeno] shears off [prey]'s [limb.display_name]!"))
		playsound(prey, 'sound/effects/gibbed.ogg', 30, TRUE)
		limb.droplimb(FALSE, FALSE, RAVAGER_MANTIS)
	return ..()

/datum/action/xeno_action/verb/verb_mantis_grip()
	set category = "Alien"
	set name = "Death Grip"
	set hidden = TRUE
	handle_xeno_macro(src, "Death Grip")

/datum/action/xeno_action/verb/verb_mantis_counter()
	set category = "Alien"
	set name = "Counterstrike"
	set hidden = TRUE
	handle_xeno_macro(src, "Counterstrike")

/datum/action/xeno_action/verb/verb_mantis_dismember()
	set category = "Alien"
	set name = "Dismember"
	set hidden = TRUE
	handle_xeno_macro(src, "Dismember")

/datum/action/xeno_action/verb/verb_mantis_guillotine()
	set category = "Alien"
	set name = "Guillotine"
	set hidden = TRUE
	handle_xeno_macro(src, "Guillotine")

#undef MANTIS_MAX_STACKS
#undef MANTIS_DECAY_INTERVAL
#undef MANTIS_ICON
#undef TRAIT_MANTIS_GRIP
#undef TRAIT_MANTIS_HELD
