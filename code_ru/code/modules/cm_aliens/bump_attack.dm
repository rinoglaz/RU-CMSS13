/mob/living/carbon/xenomorph/proc/try_bump_attack(mob/living/carbon/human/target)
	if(islarva(src) || isfacehugger(src) || is_mob_incapacitated(TRUE) || is_mob_restrained())
		return FALSE
	if(target.stat == DEAD || HAS_TRAIT(target, TRAIT_CLOAKED) || !target.Adjacent(src))
		return FALSE

	// Keep the target in place between slashes.
	if(world.time <= next_move)
		return TRUE
	return UnarmedAttack(target, TRUE)
