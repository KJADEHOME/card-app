-- Roll back TASK-CR-0104-P to the four-field 0026 implementation.
-- No portfolio data is deleted.

BEGIN;

CREATE OR REPLACE FUNCTION public.refresh_user_portfolio(p_user_id UUID)
RETURNS TABLE(
  out_total_value NUMERIC,
  out_total_cost NUMERIC,
  out_profit NUMERIC,
  out_profit_pct NUMERIC
) AS $$
DECLARE
  v_total_value NUMERIC(12,2) := 0;
  v_total_cost NUMERIC(12,2) := 0;
  v_profit NUMERIC(12,2) := 0;
BEGIN
  SELECT
    COALESCE(SUM(COALESCE(cm.mark_price, cm.final_price) * pi.quantity), 0),
    COALESCE(SUM(pi.avg_buy_price * pi.quantity), 0),
    COALESCE(SUM((COALESCE(cm.mark_price, cm.final_price) - pi.avg_buy_price) * pi.quantity), 0)
  INTO v_total_value, v_total_cost, v_profit
  FROM public.portfolio_items AS pi
  LEFT JOIN public.card_market AS cm
    ON cm.card_name = pi.card_name
    AND cm.series = pi.series
    AND cm.rarity = pi.rarity
  WHERE pi.user_id = p_user_id;

  INSERT INTO public.user_portfolio (
    user_id, total_asset_value, total_cost,
    profit_loss, profit_percent, updated_at
  ) VALUES (
    p_user_id, v_total_value, v_total_cost, v_profit,
    CASE WHEN v_total_cost > 0 THEN ROUND(v_profit / v_total_cost * 100, 2) ELSE 0 END,
    NOW()
  )
  ON CONFLICT (user_id)
  DO UPDATE SET
    total_asset_value = EXCLUDED.total_asset_value,
    total_cost = EXCLUDED.total_cost,
    profit_loss = EXCLUDED.profit_loss,
    profit_percent = EXCLUDED.profit_percent,
    updated_at = EXCLUDED.updated_at;

  out_total_value := v_total_value;
  out_total_cost := v_total_cost;
  out_profit := v_profit;
  out_profit_pct := CASE
    WHEN v_total_cost > 0 THEN ROUND(v_profit / v_total_cost * 100, 2)
    ELSE 0
  END;
  RETURN NEXT;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

COMMIT;
