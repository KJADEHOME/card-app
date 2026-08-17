-- Rollback for TASK-CR-0104-L / migration 0051.
-- Removes only the automatic synchronization objects. Existing collections,
-- portfolio items and portfolio aggregates are intentionally preserved.

BEGIN;

DROP TRIGGER IF EXISTS trg_collection_auto_sync_portfolio ON public.user_collections;
DROP FUNCTION IF EXISTS public.auto_sync_collection_to_portfolio();

COMMIT;
