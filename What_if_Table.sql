CREATE OR REPLACE FUNCTION calc_reorder_point(p_sku TEXT, p_lead_time INT, p_z NUMERIC)
RETURNS NUMERIC
LANGUAGE sql
STABLE
AS $$
    SELECT ROUND(
        (
            (AVG(daily_demand) * p_lead_time)
            + p_z * (STDDEV_SAMP(actual_demand) / SQRT(30)) * SQRT(p_lead_time)
        )::numeric
    , 2)
    FROM view_fact_all
    WHERE sku = p_sku;
$$;