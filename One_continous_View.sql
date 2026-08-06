--A unified 3-year view.one continuous view instead of three separate tables--

Create view view_fact_all as 
    SELECT * FROM fact_2024
    UNION all select * FROM fact_2025
    Union all select * FROM fact_2026;