-- DB-21, part 1: the relationship and place helpers the visibility rule is built from (system
-- architecture §7.1; contracts.md §2). Every other task asks "are these two friends?", "is either
-- blocked?" or "can this viewer see this place?" through these, never by reading Isaac's tables.
-- private.can_view, post_audience, post_audience_pending and the public projection read Tolu's
-- posts table, so they follow in part 2 once DB-31 lands. Each helper answers false, never null,
-- for a missing member or a guest (null viewer). For the helpers that grant access (is_friend,
-- is_follower, place_visible) false is the safe answer. For is_blocked and is_muted false means
-- "allow", so a caller must send guests to the public projection before it checks a block.
-- Ported from the prototype (prototypes/architecture-check/schema.sql), which checked the rule
-- against an independent model. Drafted by Junior for Isaac, 2026-10-22.
BEGIN;

-- The viewer follows the author (an approved follower of a private account, FR-SOC-03).
CREATE FUNCTION private.is_follower(p_viewer uuid, p_author uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM app.follows AS follow
    WHERE follow.follower_id = p_viewer AND follow.followed_id = p_author
  );
$function$;

-- Friends are two people who follow each other (FR-SOC-02), derived on read and never stored.
CREATE FUNCTION private.is_friend(p_a uuid, p_b uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM app.follows AS follow
    WHERE follow.follower_id = p_a AND follow.followed_id = p_b
  ) AND EXISTS (
    SELECT 1 FROM app.follows AS follow
    WHERE follow.follower_id = p_b AND follow.followed_id = p_a
  );
$function$;

-- Either has blocked the other. block_pairs holds every block in both orders, so one direction
-- is enough, whoever the blocker was (NOW-SF-006).
CREATE FUNCTION private.is_blocked(p_a uuid, p_b uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM app.block_pairs AS block
    WHERE block.a_id = p_a AND block.b_id = p_b
  );
$function$;

-- The viewer has muted the author. Mute only hides posts from the muter's feeds (F-06); it is
-- not part of can_view, and the muted member never learns of it.
CREATE FUNCTION private.is_muted(p_viewer uuid, p_author uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM app.mutes AS mute
    WHERE mute.member_id = p_viewer AND mute.muted_id = p_author
  );
$function$;

-- The author's active followers, for the publish step's inbox rows (DB-34). The caller still
-- checks can_view for each one, since a follow alone doesn't open a friends-only or list post.
CREATE FUNCTION private.followers_of(p_author uuid)
RETURNS SETOF uuid
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT follow.follower_id
  FROM app.follows AS follow
  JOIN app.members AS member ON member.id = follow.follower_id
  WHERE follow.followed_id = p_author
    AND member.status = 'active';
$function$;

-- A place's posts can be seen only where the place itself can: live and closed places for
-- everyone (closed keeps members' history), a pending place only for its adder and the adder's
-- friends (FR-PLC-07, NFR-SAFE-02). Merged and rejected places show nothing. A read that needs
-- speed may write this inline; the property test (SEC-11) checks every copy against the
-- independent model, not against each other, so two copies can't be wrong together.
CREATE FUNCTION private.place_visible(p_place uuid, p_viewer uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1 FROM app.places AS place
    WHERE place.id = p_place
      AND (
        place.status IN ('live', 'closed')
        OR (
          place.status = 'pending'
          AND p_viewer IS NOT NULL
          AND place.added_by IS NOT NULL
          AND (
            place.added_by = p_viewer
            -- A block already ends the friendship (DB-23); checked again so a missed clean-up
            -- can't show a blocked person the adder's new, unchecked place.
            OR (private.is_friend(place.added_by, p_viewer) AND NOT private.is_blocked(place.added_by, p_viewer))
          )
        )
      )
  );
$function$;

REVOKE ALL ON FUNCTION
  private.is_follower(uuid, uuid),
  private.is_friend(uuid, uuid),
  private.is_blocked(uuid, uuid),
  private.is_muted(uuid, uuid),
  private.followers_of(uuid),
  private.place_visible(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
