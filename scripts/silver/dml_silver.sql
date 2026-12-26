-- Inserting clean data in silver layer in crm_cust_info table
WITH temp AS (
    SELECT *,
        ROW_NUMBER() OVER (
            PARTITION BY cst_id
            ORDER BY cst_create_date DESC
        ) AS flag
    FROM bronze.crm_cust_info
)
INSERT INTO silver.crm_cust_info (
    cst_id,
    cst_key,
    cst_firstname,
    cst_lastname,
    cst_marital_status,
    cst_gndr,
    cst_create_date
)
SELECT
    cst_id,
    cst_key,
    TRIM(cst_firstname),
    TRIM(cst_lastname),
    CASE UPPER(TRIM(cst_marital_status))
        WHEN 'M' THEN 'Married'
        WHEN 'S' THEN 'Single'
        ELSE 'n/a'
    END,
    CASE UPPER(TRIM(cst_gndr))
        WHEN 'M' THEN 'Male'
        WHEN 'F' THEN 'Female'
        ELSE 'n/a'
    END,
    cst_create_date
FROM temp
WHERE flag = 1;


-- Insertin clean data in silver layer in crm_prd_info table
insert into silver.crm_prd_info (
	prd_id,
	cat_id,
	prd_key,
	prd_nm,
	prd_cost,
	prd_line,
	prd_start_dt,
	prd_end_dt 
)
select 
	prd_id,
	replace(substring(prd_key,1, 5), '-', '_') as cat_id,
	substring(prd_key,7, length(prd_key)) as prd_key,
	prd_nm,
	COALESCE(prd_cost, 0) as prd_cost,
	case upper(trim(prd_line))
		when 'M' then 'Mountain'
		when 'R' then 'Road'
		when 'S' then 'Other Sales'
		when 'T' then 'Touring'
		else 'n/a'
	end as prd_line,
	cast(prd_start_dt as date),
	cast(lead(prd_start_dt) OVER(partition by prd_key order by prd_start_dt) as date) -1 as prd_end_dt
from bronze.crm_prd_info;


