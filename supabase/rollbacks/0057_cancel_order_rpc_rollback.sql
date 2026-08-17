-- Roll back TASK-CR-0104-T database addition. Existing orders are preserved.
BEGIN;
DROP FUNCTION IF EXISTS public.cancel_order(UUID);
COMMIT;
