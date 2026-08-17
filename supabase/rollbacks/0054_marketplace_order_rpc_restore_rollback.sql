-- Roll back TASK-CR-0104-Q. This migration was designed for an absent RPC.
-- Existing orders, listings and escrow/payment data are not changed.

BEGIN;

DROP FUNCTION IF EXISTS public.create_marketplace_order(UUID, TEXT);

COMMIT;
