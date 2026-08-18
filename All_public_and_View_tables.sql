-- Shows all colum name and their types--
SELECT
    column_name, data_type, Ordinal_position
FROM
    Information_schema.columns
Where table_name = 'view_fact_all'
--------------------------------------------------------------------------------

-- Shows all public tables made--
Select
    table_name, table_type
From
    information_schema.tables
Where 
    table_schema = 'public' and table_type = 'BASE TABLE'
---------------------------------------------------------------------------------

--Shows all view tables maded--
Select
    table_name,table_type
From 
    information_schema.tables
Where
    table_schema = 'public' and table_type = 'VIEW'
----------------------------------------------------------------------------------

-- Shows all the public and view tables together--
Select
    table_name,
    table_type,
    table_schema
From
    information_schema.tables
Where 
    table_schema Not in ('pg_catalog','information_schema')
Order by table_name,Table_type
-----------------------------------------------------------------------------------

-- All Public table names and their  data types--
Select 
    table_name, 
    table_type 
from information_schema.tables
 Where table_schema = 'public' 
Order by table_type, table_name;
------------------------------------------------------------------------------------

--All column names and their data types for all public tables--
Select 
    table_name, 
    column_name, 
    data_type
From information_schema.columns
Where table_schema = 'public'
Order by table_name, ordinal_position;

Select * from view_fact_all;