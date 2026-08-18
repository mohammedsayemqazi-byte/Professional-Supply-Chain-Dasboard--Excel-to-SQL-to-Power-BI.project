--Use hypothetical SKU's, Lead Time, Z-score to calculate Reorder Point--

Create view reorder_point_scenarios as (
    Select d.sku,
        d.product_name,
        lt.lead_time,
        z.z_score,
        calc_reorder_point (d.sku,lt.lead_time,z.z_score) as hypothetical_reorder_point
    From dim_sku d
    Cross join (values(7),(10),(14),(18),(21),(25),(30),(35),(40),(45)) as lt(lead_time)
     Cross join (values(1.28),(1.65),(2.33))                            as z(z_score)
);

--What would SKU-101's Reorder Point be if the supplier's lead time slipped to 10 days, having service level of 2.33--
Select  calc_reorder_point ('SKU-101','10','2.33');

--What would SKU-102's Reorder Point be if the supplier's lead time slipped to 16 days, having service level of 1.28--
   Select calc_reorder_point ('SKU-102','16','1.28');
    
   SELECT unnest(string_to_array(pg_get_functiondef(oid), E'\n')) AS line
FROM pg_proc
WHERE proname = 'calc_reorder_point';