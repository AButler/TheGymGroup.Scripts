WITH filtered_customers AS (
    SELECT
        c.id AS customer_id,
        c.created
    FROM
        customers c
    WHERE
        c.created < DATE(@EndDate)
),
filtered_payment_methods AS (
    SELECT
        pm.id AS payment_method_id,
        pm.customer_id,
        pm.billing_details_name,
        pm.billing_details_email
    FROM
        payment_methods pm
    WHERE
        pm.type = 'bacs_debit'
),
excluded_metadata AS (
    SELECT
        DISTINCT cm.customer_id
    FROM
        customers_metadata cm
    WHERE
        cm.key IN ('CUSTOMER_ID', 'MemberId', 'old_id')
)
SELECT
    fc.created,
    fc.customer_id,
    fpm.payment_method_id,
    fpm.billing_details_name as name,
    fpm.billing_details_email as email,
    m.status AS mandate_status,
    m.payment_method_details_bacs_debit_network_status as bacs_status,
    m.payment_method_details_bacs_debit_reference as bacs_references
FROM
    filtered_customers fc
JOIN
    filtered_payment_methods fpm ON fc.customer_id = fpm.customer_id
LEFT JOIN
    excluded_metadata em ON fc.customer_id = em.customer_id
LEFT JOIN
    mandates m ON fpm.payment_method_id = m.payment_method
WHERE
    em.customer_id IS NULL
ORDER BY
    fc.created,
    fc.customer_id,
    fpm.payment_method_id