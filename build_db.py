"""
build_db.py
-----------
Load the 9 raw Olist CSV files into a single SQLite database (olist.db).

Design choices worth calling out:
  * Timestamps are stored as TEXT in 'YYYY-MM-DD HH:MM:SS' form. SQLite's
    strftime()/julianday() read that layout natively, so no conversion is
    needed for the date math used in the analyses.
  * Empty strings in the CSVs (e.g. an un-delivered order has no
    order_delivered_customer_date) are read as NaN by pandas and land in
    SQLite as NULL, not ''. That keeps the delivered-only filters honest.
  * Indexes are created on every join key used by the analyses so the
    window-function queries stay fast.

Run:  python build_db.py
"""

import sqlite3
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent
CSV_DIR = ROOT / "Olist_Brazilian_Eccomerce"
DB_PATH = ROOT / "olist.db"

# csv file  ->  (table name, dtype overrides)
# zip prefixes are kept as INTEGER so they join cleanly across tables.
TABLES = {
    "olist_customers_dataset.csv": ("customers", {"customer_zip_code_prefix": "Int64"}),
    "olist_geolocation_dataset.csv": ("geolocation", {"geolocation_zip_code_prefix": "Int64"}),
    "olist_order_items_dataset.csv": ("order_items", {}),
    "olist_order_payments_dataset.csv": ("order_payments", {}),
    "olist_order_reviews_dataset.csv": ("order_reviews", {"review_score": "Int64"}),
    "olist_orders_dataset.csv": ("orders", {}),
    "olist_products_dataset.csv": ("products", {}),
    "olist_sellers_dataset.csv": ("sellers", {"seller_zip_code_prefix": "Int64"}),
    "product_category_name_translation.csv": ("category_translation", {}),
}

INDEXES = [
    "CREATE INDEX IF NOT EXISTS ix_orders_customer   ON orders(customer_id)",
    "CREATE INDEX IF NOT EXISTS ix_orders_status     ON orders(order_status)",
    "CREATE INDEX IF NOT EXISTS ix_items_order       ON order_items(order_id)",
    "CREATE INDEX IF NOT EXISTS ix_items_product     ON order_items(product_id)",
    "CREATE INDEX IF NOT EXISTS ix_items_seller      ON order_items(seller_id)",
    "CREATE INDEX IF NOT EXISTS ix_reviews_order     ON order_reviews(order_id)",
    "CREATE INDEX IF NOT EXISTS ix_customers_unique  ON customers(customer_unique_id)",
    "CREATE INDEX IF NOT EXISTS ix_products_category ON products(product_category_name)",
]


def main() -> None:
    if not CSV_DIR.exists():
        raise SystemExit(f"CSV folder not found: {CSV_DIR}")

    if DB_PATH.exists():
        DB_PATH.unlink()  # rebuild clean every run

    conn = sqlite3.connect(DB_PATH)
    try:
        for csv_name, (table, dtypes) in TABLES.items():
            path = CSV_DIR / csv_name
            # encoding='utf-8-sig' strips the BOM on the translation file.
            df = pd.read_csv(path, dtype=dtypes, encoding="utf-8-sig")
            df.to_sql(table, conn, if_exists="replace", index=False)
            print(f"  loaded {table:<20} {len(df):>8,} rows")

        cur = conn.cursor()
        for stmt in INDEXES:
            cur.execute(stmt)
        conn.commit()
        print(f"  built {len(INDEXES)} indexes")

        # sanity check
        n = cur.execute("SELECT COUNT(*) FROM orders").fetchone()[0]
        print(f"\nDone -> {DB_PATH}  ({n:,} orders)")
    finally:
        conn.close()


if __name__ == "__main__":
    print("Building olist.db ...")
    main()
