CREATE TABLE IF NOT EXISTS `dwh.orders_status_scd` (
    order_id INT64 NOT NULL,
    status STRING NOT NULL,
    valid_from TIMESTAMP NOT NULL,
    valid_to TIMESTAMP,
    is_current BOOL NOT NULL,
    src_updated_at TIMESTAMP NOT NULL,
    row_hash STRING NOT NULL,
    inserted_at TIMESTAMP NOT NULL,
    updated_at TIMESTAMP NOT NULL
)
PARTITION BY DATE(valid_from)
CLUSTER BY order_id;

CREATE TEMP TABLE src_latest AS
WITH ranked_source AS (
    SELECT
        order_id,
        status,
        updated_at AS src_updated_at,
        TO_HEX(SHA256(CONCAT(CAST(order_id AS STRING), '|', status))) AS row_hash,
        ROW_NUMBER() OVER (
            PARTITION BY order_id
            ORDER BY updated_at DESC, status DESC
        ) AS rn
    FROM `stg_orders`
    WHERE order_id IS NOT NULL
      AND status IS NOT NULL
      AND updated_at IS NOT NULL
)
SELECT
    order_id,
    status,
    src_updated_at,
    row_hash
FROM ranked_source
WHERE rn = 1;

UPDATE `dwh.orders_status_scd` AS tgt
SET
    valid_to = src.src_updated_at,
    is_current = FALSE,
    updated_at = CURRENT_TIMESTAMP()
FROM src_latest AS src
WHERE tgt.order_id = src.order_id
  AND tgt.is_current = TRUE
  AND tgt.row_hash != src.row_hash
  AND tgt.valid_from < src.src_updated_at;

INSERT INTO `dwh.orders_status_scd` (
    order_id,
    status,
    valid_from,
    valid_to,
    is_current,
    src_updated_at,
    row_hash,
    inserted_at,
    updated_at
)
SELECT
    src.order_id,
    src.status,
    src.src_updated_at AS valid_from,
    NULL AS valid_to,
    TRUE AS is_current,
    src.src_updated_at,
    src.row_hash,
    CURRENT_TIMESTAMP() AS inserted_at,
    CURRENT_TIMESTAMP() AS updated_at
FROM src_latest AS src
LEFT JOIN `dwh.orders_status_scd` AS cur
    ON cur.order_id = src.order_id
   AND cur.is_current = TRUE
WHERE cur.order_id IS NULL
   OR cur.row_hash != src.row_hash;
