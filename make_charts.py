"""
make_charts.py
--------------
Render the five analyses as PNG charts into charts/ for the README.

Design notes:
  * Colors come from a validated categorical/sequential palette (not matplotlib
    defaults): blue #2a78d6, aqua #1baf7a, status green #0ca30c / red #d03b3b,
    and a light->dark blue ramp for the sequential heatmap.
  * One axis per chart (no dual-axis): the Pareto puts both the per-seller share
    and the cumulative share on the same 0-100% axis.
  * Charts read on both GitHub light and dark themes (white surface, dark ink).

Run:  python make_charts.py   (after build_db.py)
"""

from pathlib import Path

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd
import sqlite3
from matplotlib.colors import LinearSegmentedColormap

ROOT = Path(__file__).resolve().parent
DB = ROOT / "olist.db"
OUT = ROOT / "charts"
OUT.mkdir(exist_ok=True)

# ---- palette (validated categorical + sequential) --------------------------
BLUE, AQUA = "#2a78d6", "#1baf7a"
GOOD, CRIT = "#0ca30c", "#d03b3b"
INK, INK2, GRID = "#0b0b0b", "#52514e", "#e6e6e3"
SEQ = LinearSegmentedColormap.from_list("olist_blue", ["#eef5fd", "#2a78d6", "#0d366b"])

plt.rcParams.update({
    "figure.dpi": 150, "savefig.dpi": 150, "savefig.bbox": "tight",
    "font.size": 11, "axes.titlesize": 13, "axes.titleweight": "bold",
    "text.color": INK, "axes.labelcolor": INK2, "axes.edgecolor": GRID,
    "xtick.color": INK2, "ytick.color": INK2, "figure.facecolor": "white",
    "axes.facecolor": "white",
})


def _clean(ax):
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.grid(axis="y", color=GRID, linewidth=0.8, zorder=0)
    ax.set_axisbelow(True)


def q(sql):
    with sqlite3.connect(DB) as c:
        return pd.read_sql_query(sql, c)


# ---- 01: GMV trend + 3-mo rolling average ----------------------------------
def chart_gmv():
    df = pd.read_csv(ROOT / "outputs" / "01_monthly_gmv_rolling_mom.csv")
    df = df[df["orders"] >= 30]  # drop near-empty edge months (2016-09/12)
    x = range(len(df))
    fig, ax = plt.subplots(figsize=(10, 4.6))
    ax.plot(x, df["gmv"] / 1000, color=BLUE, lw=2, marker="o", ms=4, label="Monthly GMV", zorder=3)
    ax.plot(x, df["gmv_3mo_rolling_avg"] / 1000, color=AQUA, lw=2.4, ls="--",
            label="3-month rolling avg", zorder=4)
    ax.set_xticks(list(x))
    ax.set_xticklabels(df["order_month"], rotation=45, ha="right", fontsize=8)
    ax.set_ylabel("GMV (R$ thousands)")
    ax.set_title("Monthly GMV grew ~10× over 2017, peaking on Black Friday (Nov 2017)")
    peak = df["gmv"].idxmax()
    pi = df.index.get_loc(peak)
    ax.annotate("R$988k", (pi, df.loc[peak, "gmv"] / 1000), textcoords="offset points",
                xytext=(0, 8), ha="center", fontsize=9, color=BLUE, fontweight="bold")
    _clean(ax)
    ax.legend(frameon=False, loc="upper left")
    fig.savefig(OUT / "01_gmv_trend.png")
    plt.close(fig)


# ---- 02: category revenue heatmap, states x categories ---------------------
def chart_category_heatmap():
    df = q("""
        SELECT c.customer_state AS state,
               COALESCE(t.product_category_name_english, p.product_category_name,'(unknown)') AS category,
               SUM(oi.price) AS revenue
        FROM order_items oi
        JOIN orders o    ON o.order_id=oi.order_id
        JOIN customers c ON c.customer_id=o.customer_id
        LEFT JOIN products p ON p.product_id=oi.product_id
        LEFT JOIN category_translation t ON t.product_category_name=p.product_category_name
        WHERE o.order_status='delivered'
        GROUP BY state, category
    """)
    top_states = df.groupby("state")["revenue"].sum().nlargest(8).index
    top_cats = df.groupby("category")["revenue"].sum().nlargest(8).index
    m = (df[df.state.isin(top_states) & df.category.isin(top_cats)]
         .pivot_table(index="state", columns="category", values="revenue", fill_value=0)
         .reindex(index=top_states, columns=top_cats)) / 1000

    fig, ax = plt.subplots(figsize=(10, 5))
    im = ax.imshow(m.values, cmap=SEQ, aspect="auto")
    ax.set_xticks(range(len(top_cats)))
    ax.set_xticklabels([c.replace("_", " ") for c in top_cats], rotation=40, ha="right", fontsize=8)
    ax.set_yticks(range(len(top_states)))
    ax.set_yticklabels(top_states, fontsize=9)
    hi = m.values.max()
    for i in range(m.shape[0]):
        for j in range(m.shape[1]):
            v = m.values[i, j]
            ax.text(j, i, f"{v:,.0f}", ha="center", va="center", fontsize=7,
                    color="white" if v > hi * 0.55 else INK2)
    ax.set_title("Category revenue (R$k) by state — SP dominates every category")
    cb = fig.colorbar(im, ax=ax, shrink=0.8)
    cb.set_label("Revenue (R$ thousands)", fontsize=9)
    cb.outline.set_visible(False)
    fig.savefig(OUT / "02_category_by_state.png")
    plt.close(fig)


# ---- 03: seller Pareto (per-seller share + cumulative, one % axis) ---------
def chart_seller_pareto():
    df = q("""
        WITH s AS (
            SELECT oi.seller_id, SUM(oi.price) rev
            FROM order_items oi JOIN orders o ON o.order_id=oi.order_id
            WHERE o.order_status='delivered' GROUP BY oi.seller_id)
        SELECT rev FROM s ORDER BY rev DESC
    """)
    total = df["rev"].sum()
    df["share"] = 100 * df["rev"] / total
    df["cum"] = df["share"].cumsum()
    n = 50
    d = df.head(n).reset_index(drop=True)
    x = range(len(d))
    fig, ax = plt.subplots(figsize=(10, 4.6))
    ax.bar(x, d["share"], color=BLUE, width=0.8, label="Individual seller share", zorder=3)
    ax.plot(x, d["cum"], color=CRIT, lw=2.2, label="Cumulative share", zorder=4)
    ax.set_ylabel("Share of total GMV (%)")
    ax.set_xlabel(f"Seller rank (top {n} of {len(df):,})")
    ax.set_title("Revenue is long-tailed: top seller only 1.7%, top 50 ≈ 33% of GMV")
    ax.axhline(d["cum"].iloc[-1], color=INK2, lw=0.8, ls=":", zorder=2)
    ax.annotate(f"top {n}: {d['cum'].iloc[-1]:.0f}%", (n - 1, d["cum"].iloc[-1]),
                textcoords="offset points", xytext=(-4, 6), ha="right", fontsize=9, color=CRIT)
    _clean(ax)
    ax.legend(frameon=False, loc="center right")
    fig.savefig(OUT / "03_seller_pareto.png")
    plt.close(fig)


# ---- 04: review score by delivery-delay bucket -----------------------------
def chart_delivery():
    df = pd.read_csv(ROOT / "outputs" / "04b_delivery_delay_buckets.csv")
    labels = {"1_early_10plus_days": "Early\n(10+ days)", "2_early_0_to_10_days": "Early\n(0–10 d)",
              "3_exactly_on_estimate": "On\nestimate", "4_late_1_to_5_days": "Late\n(1–5 d)",
              "5_late_6_to_15_days": "Late\n(6–15 d)", "6_late_15plus_days": "Late\n(15+ d)"}
    df["lab"] = df["delay_bucket"].map(labels)
    colors = [GOOD if s >= 4 else (BLUE if s >= 3 else CRIT) for s in df["avg_review_score"]]
    x = range(len(df))
    fig, ax = plt.subplots(figsize=(9, 4.8))
    ax.bar(x, df["avg_review_score"], color=colors, width=0.72, zorder=3)
    for i, (s, o) in enumerate(zip(df["avg_review_score"], df["orders"])):
        ax.text(i, s + 0.06, f"{s:.2f}★", ha="center", fontsize=10, fontweight="bold", color=INK)
        ax.text(i, 0.12, f"n={o:,}", ha="center", fontsize=7.5, color="white")
    ax.set_xticks(list(x))
    ax.set_xticklabels(df["lab"], fontsize=8.5)
    ax.set_ylabel("Average review score (1–5)")
    ax.set_ylim(0, 5)
    ax.set_title("Late delivery collapses ratings: 4.3★ when early → 1.7★ when 15+ days late")
    _clean(ax)
    fig.savefig(OUT / "04_delivery_vs_review.png")
    plt.close(fig)


# ---- 05: the customer_id vs customer_unique_id gotcha -----------------------
def chart_repeat_gotcha():
    df = pd.read_csv(ROOT / "outputs" / "05_repeat_purchase_id_vs_unique.csv")
    order = ["customer_id (WRONG - inflates uniqueness)", "customer_unique_id (correct)"]
    df = df.set_index("keyed_by").reindex(order).reset_index()
    labels = ["Keyed by customer_id\n(one ID per order → wrong)",
              "Keyed by customer_unique_id\n(the real person → correct)"]
    colors = [CRIT, GOOD]
    x = range(len(df))
    fig, ax = plt.subplots(figsize=(8, 4.6))
    ax.bar(x, df["repeat_rate_pct"], color=colors, width=0.55, zorder=3)
    for i, (r, rc) in enumerate(zip(df["repeat_rate_pct"], df["repeat_customers"])):
        ax.text(i, r + 0.12, f"{r:.2f}%", ha="center", fontsize=14, fontweight="bold", color=INK)
        if r > 1:  # count sits inside the tall bar; above the axis for the flat one
            ax.text(i, r - 0.25, f"{rc:,}\nrepeat customers", ha="center", va="top",
                    fontsize=9.5, color="white")
        else:
            ax.text(i, 0.35, f"{rc:,}\nrepeat customers", ha="center", va="bottom",
                    fontsize=9.5, color=INK2)
    ax.set_xticks(list(x))
    ax.set_xticklabels(labels, fontsize=9)
    ax.set_ylabel("Repeat-purchase rate (%)")
    ax.set_ylim(0, 4)
    ax.set_title("Same data, two answers — the key choice makes or breaks retention analysis")
    _clean(ax)
    fig.savefig(OUT / "05_repeat_gotcha.png")
    plt.close(fig)


if __name__ == "__main__":
    print("Rendering charts ...")
    chart_gmv()
    chart_category_heatmap()
    chart_seller_pareto()
    chart_delivery()
    chart_repeat_gotcha()
    for p in sorted(OUT.glob("*.png")):
        print(f"  {p.name}")
    print(f"\nCharts -> {OUT}")
