--calculates the Reorder Point (ROP) for a specific SKU, based on its data over 3 years--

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

Create  function reorder_point (R_sku text,R_lead_time int,R_z_score Numeric)
Returns numeric
language sql
stable
as $$
Select round(
    (
        (avg(daily_demand) * R_lead_time) + R_z_score * (stddev_samp(actual_demand)/sqrt(30)) * sqrt(R_lead_time))::numeric,2)
From view_fact_all
where sku = R_sku
$$;

