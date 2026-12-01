"""Generate paper figures (Fig. 3 to Fig. 6) in paper/figures/.

Reads MATLAB-exported trace panels/overlay from results/figures/ and verified
CSV tables from results/tables/. Writes vector PDF and 600 DPI PNG to paper/figures/.
"""
import csv
import os
import shutil
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
import pymupdf

HERE = os.path.dirname(os.path.abspath(__file__))
FIG_DIR = os.path.join(HERE, "figures")
RES_FIG_DIR = os.path.abspath(os.path.join(HERE, "..", "results", "figures"))
TAB_DIR = os.path.abspath(os.path.join(HERE, "..", "results", "tables"))

plt.rcParams.update({
    "font.family": "serif",
    "font.serif": ["Times New Roman", "Times", "DejaVu Serif"],
    "mathtext.fontset": "stix",
    "font.size": 7.5,
    "axes.titlesize": 8.0,
    "axes.labelsize": 7.5,
    "xtick.labelsize": 6.8,
    "ytick.labelsize": 6.8,
    "legend.fontsize": 6.4,
    "axes.linewidth": 0.65,
    "xtick.major.width": 0.55,
    "ytick.major.width": 0.55,
    "xtick.direction": "in",
    "ytick.direction": "in",
})


def load_csv(name):
    with open(os.path.join(TAB_DIR, name), encoding="utf-8") as f:
        return list(csv.DictReader(f))


def save_fig(fig, stem):
    os.makedirs(FIG_DIR, exist_ok=True)
    pdf_path = os.path.join(FIG_DIR, stem + ".pdf")
    png_path = os.path.join(FIG_DIR, stem + ".png")
    fig.savefig(pdf_path, bbox_inches="tight", pad_inches=0.02)
    fig.savefig(png_path, dpi=600, bbox_inches="tight", pad_inches=0.02)
    plt.close(fig)
    doc = pymupdf.open(pdf_path)
    r = doc[0].rect
    doc.close()
    print(f"Exported {stem}: {r.width/72:.2f} x {r.height/72:.2f} in")


def make_fig3_sensors_and_leak():
    """Losslessly tile panel_s1_sensors and panel_s4_leak side-by-side into Fig. 3."""
    os.makedirs(FIG_DIR, exist_ok=True)
    p_left = os.path.join(RES_FIG_DIR, "panel_s1_sensors.pdf")
    p_right = os.path.join(RES_FIG_DIR, "panel_s4_leak.pdf")
    pdf_path = os.path.join(FIG_DIR, "fig3_sensors_and_leak.pdf")
    png_path = os.path.join(FIG_DIR, "fig3_sensors_and_leak.png")
    if not (os.path.isfile(p_left) and os.path.isfile(p_right)):
        if os.path.isfile(pdf_path):
            print("Skipping fig3_sensors_and_leak (MATLAB panels missing; keeping existing paper/figures/fig3_sensors_and_leak.pdf)")
            return
        raise FileNotFoundError(
            "Missing results/figures/panel_s1_sensors.pdf or panel_s4_leak.pdf. "
            "Run MATLAB scripts/make_paper_figures.m first."
        )

    dL = pymupdf.open(p_left)
    dR = pymupdf.open(p_right)
    rL, rR = dL[0].rect, dR[0].rect

    total_w = 7.16 * 72.0
    gap = 14.0
    panel_w = (total_w - gap) / 2.0
    hL = panel_w * (rL.height / rL.width)
    hR = panel_w * (rR.height / rR.width)
    total_h = max(hL, hR) + 14.0

    out = pymupdf.open()
    page = out.new_page(width=total_w, height=total_h)
    yL0 = 14.0 + (total_h - 14.0 - hL) / 2.0
    yR0 = 14.0 + (total_h - 14.0 - hR) / 2.0
    page.show_pdf_page(pymupdf.Rect(0, yL0, panel_w, yL0 + hL), dL, 0)
    page.show_pdf_page(pymupdf.Rect(panel_w + gap, yR0, total_w, yR0 + hR), dR, 0)

    page.insert_text((2, 10), "(a) Virtual sensor acquisition & demand EMA (S1)", fontname="tibo", fontsize=8.0, color=(0, 0, 0))
    page.insert_text((panel_w + gap + 2, 10), "(b) O(1) leak residual & 0.90-m gating (S4)", fontname="tibo", fontsize=8.0, color=(0, 0, 0))

    out.save(pdf_path)
    page.get_pixmap(dpi=600).save(png_path)
    out.close()
    dL.close()
    dR.close()
    print(f"Exported fig3_sensors_and_leak: {total_w/72:.2f} x {total_h/72:.2f} in")


def copy_fig4_s1_overlay():
    """Copy MATLAB-generated Fig. 4 overlay into paper/figures/."""
    os.makedirs(FIG_DIR, exist_ok=True)
    src_pdf = os.path.join(RES_FIG_DIR, "fig4_s1_overlay.pdf")
    src_png = os.path.join(RES_FIG_DIR, "fig4_s1_overlay.png")
    dst_pdf = os.path.join(FIG_DIR, "fig4_s1_overlay.pdf")
    dst_png = os.path.join(FIG_DIR, "fig4_s1_overlay.png")
    if os.path.isfile(src_pdf):
        shutil.copy2(src_pdf, dst_pdf)
        if os.path.isfile(src_png):
            shutil.copy2(src_png, dst_png)
        doc = pymupdf.open(dst_pdf)
        r = doc[0].rect
        doc.close()
        print(f"Copied fig4_s1_overlay: {r.width/72:.2f} x {r.height/72:.2f} in")
    elif os.path.isfile(dst_pdf):
        print("Skipping fig4_s1_overlay (MATLAB export missing; keeping existing paper/figures/fig4_s1_overlay.pdf)")
    else:
        raise FileNotFoundError(
            "Missing results/figures/fig4_s1_overlay.pdf. "
            "Run MATLAB scripts/make_paper_figures.m first."
        )


def make_fig5_pareto_ablation_rate():
    """3-panel row: (a) Pareto vs 57 fixed bands, (b) Ablation, (c) Sampling rate & FA."""
    fig, axes = plt.subplots(1, 3, figsize=(7.6, 2.00), gridspec_kw={"width_ratios": [1.12, 1.12, 1.00], "wspace": 0.50})

    # Panel (a): Pareto
    ax = axes[0]
    t16 = load_csv("T16_pareto_fixed_vs_P2.csv")
    fx = [r for r in t16 if r["design"] == "fixed"]
    sx = np.array([float(r["starts_ratio"]) for r in fx])
    by = np.array([float(r["below_pct_worst"]) for r in fx])
    hoff = np.array([float(r["h_off"]) for r in fx])
    sc = ax.scatter(sx, by, c=hoff, cmap="viridis", s=16, alpha=0.88, edgecolors="none", zorder=2)

    pareto_raw = sorted([r for r in fx if r["pareto_optimal"] == "1"], key=lambda r: (float(r["starts_ratio"]), float(r["below_pct_worst"])))
    pareto = []
    best_y = 1e9
    for r in pareto_raw:
        yv = float(r["below_pct_worst"])
        if yv < best_y - 1e-6:
            pareto.append(r)
            best_y = yv
    if pareto:
        px = [float(r["starts_ratio"]) for r in pareto]
        py = [float(r["below_pct_worst"]) for r in pareto]
        ax.step(px, py, where="post", color="black", lw=0.95, zorder=3, label="Fixed front")

    b1 = [r for r in t16 if r["design"] == "fixed" and float(r["h_on"]) == 0.8 and float(r["h_off"]) == 1.5][0]
    p2 = [r for r in t16 if r["design"] == "P2 adaptive"][0]
    ax.scatter([float(b1["starts_ratio"])], [float(b1["below_pct_worst"])], marker="s", s=34, c="#1D4ED8", edgecolors="k", lw=0.6, zorder=4, label="B1")
    ax.scatter([float(p2["starts_ratio"])], [float(p2["below_pct_worst"])], marker="*", s=90, c="#DC2626", edgecolors="k", lw=0.5, zorder=5, label="P2")

    cb = fig.colorbar(sc, ax=ax, pad=0.02, fraction=0.048)
    cb.ax.tick_params(labelsize=5.8, length=2)
    cb.set_label(r"$h_{\mathrm{off}}$ (m)", fontsize=6.4, labelpad=1)
    ax.set_xlabel("Starts / B1 (mean)", labelpad=2)
    ax.set_ylabel("Worst below-floor (%)", labelpad=2)
    ax.set_title("(a) 57 fixed bands vs. P2", fontweight="bold", pad=4)
    ax.set_xlim(0.50, 2.45)
    ax.set_ylim(10.8, 15.6)
    ax.grid(True, ls=":", lw=0.45, alpha=0.6)
    ax.legend(loc="upper right", frameon=True, framealpha=0.92, edgecolor="#CBD5E1", handletextpad=0.3, borderpad=0.25)

    # Panel (b): Ablation on key scenarios
    ax = axes[1]
    t15 = load_csv("T15_ablation.csv")
    scens = ["S1", "S4", "S7", "S10", "C3"]
    variants = ["P2-A", "P2-B", "P2-C", "P2-gate"]
    colors = ["#2563EB", "#EA580C", "#EAB308", "#7C3AED"]
    x = np.arange(len(scens))
    w = 0.19
    for j, (var, col) in enumerate(zip(variants, colors)):
        vals = []
        for s in scens:
            row = [r for r in t15 if r["scen"] == s and r["variant"] == var][0]
            vals.append(float(row["starts_day_pct_vs_P2"]))
        ax.bar(x + (j - 1.5) * w, vals, width=w, color=col, edgecolor="k", lw=0.4, label=var, zorder=3)
    ax.axhline(0, color="k", lw=0.6)
    ax.set_xticks(x)
    ax.set_xticklabels(scens)
    ax.set_ylabel(r"$\Delta$ starts vs. P2 (%)", labelpad=2)
    ax.set_xlabel("Scenario", labelpad=2)
    ax.set_title("(b) Component ablation", fontweight="bold", pad=4)
    ax.set_ylim(-24, 63)
    ax.set_xlim(-0.55, 4.72)
    ax.grid(True, axis="y", ls=":", lw=0.45, alpha=0.6)
    ax.legend(loc="upper left", ncol=2, frameon=True, framealpha=0.92, edgecolor="#CBD5E1", columnspacing=0.6, handlelength=1.1, handletextpad=0.3, borderpad=0.25)
    ax.plot(4 + 0.5 * w, 0.0, marker="s", ms=3.2, mfc="#EAB308", mec="k", mew=0.4, zorder=4)
    ax.annotate("S10 P2-B:\n+2.4 pp below", xy=(3 - 0.5 * w, -8.5), xytext=(2.02, -14.5),
                fontsize=5.6, color="#9A3412", ha="center", va="center",
                arrowprops=dict(arrowstyle="->", lw=0.55, color="#9A3412"))
    ax.annotate("C3 P2-C (0%):\n88.5 L unmet", xy=(4 + 0.5 * w, -1.2), xytext=(3.88, -14.5),
                fontsize=5.5, color="#854D0E", ha="center", va="center",
                arrowprops=dict(arrowstyle="->", lw=0.55, color="#854D0E"))

    # Panel (c): Sampling rate trade-off (Ops/s vs Healthy FA/24h)
    ax = axes[2]
    t13 = load_csv("T13_rate_sensitivity.csv")
    ts_vals = [1, 5, 10]
    p2_ops = [float([r for r in t13 if r["method"] == "P2" and int(r["Ts"]) == t][0]["ops_per_s_mean"]) for t in ts_vals]
    b1_fa = [float([r for r in t13 if r["method"] == "B1" and int(r["Ts"]) == t][0]["fa_healthy_24h_mean"]) for t in ts_vals]
    p2_fa = [float([r for r in t13 if r["method"] == "P2" and int(r["Ts"]) == t][0]["fa_healthy_24h_mean"]) for t in ts_vals]

    l1 = ax.plot(ts_vals, p2_ops, "-o", color="#1D4ED8", lw=1.2, ms=4, label="P2 ops/s (left)")
    ax.set_yscale("log")
    ax.set_ylim(5, 340)
    ax.set_xticks(ts_vals)
    ax.set_xlabel(r"Sampling period $T_s$ (s)", labelpad=2)
    ax.set_ylabel("P2 throughput (ops/s)", color="#1D4ED8", labelpad=2)
    ax.tick_params(axis="y", colors="#1D4ED8")
    ax.grid(True, ls=":", lw=0.45, alpha=0.6)

    ax2 = ax.twinx()
    l2 = ax2.plot(ts_vals, b1_fa, "--s", color="#DC2626", lw=1.1, ms=3.5, label="B1 leak FA/d")
    l3 = ax2.plot(ts_vals, p2_fa, "-^", color="#EA580C", lw=1.1, ms=3.8, label="P2 leak FA/d")
    ax2.set_ylim(-0.04, 0.72)
    ax2.set_ylabel("Healthy leak FA/day", color="#B91C1C", labelpad=2)
    ax2.tick_params(axis="y", colors="#B91C1C")
    ax2.tick_params(labelsize=6.5)

    ax.axvline(5, color="#059669", ls=":", lw=0.9)
    ax.text(5.25, 118, r"$T_s=5$ s:" + "\n0 FA, 30 ops/s", fontsize=5.8, color="#047857",
            bbox=dict(boxstyle="round,pad=0.2", fc="#ECFDF5", ec="#059669", lw=0.5))
    ax.set_title("(c) Rate vs. leak false alarms", fontweight="bold", pad=4)

    lines = l1 + l2 + l3
    labels = [l.get_label() for l in lines]
    ax.legend(lines, labels, loc="lower left", bbox_to_anchor=(0.02, 0.11), frameon=True, framealpha=0.95, edgecolor="#CBD5E1", handlelength=1.3, handletextpad=0.3, borderpad=0.22, fontsize=5.8)

    save_fig(fig, "fig5_pareto_ablation_rate")


def make_fig6_fleet_summary():
    """3-panel row: (a) Fleet Peak Draw, (b) Worst Low-P %, (c) Partial Adoption."""
    fig, axes = plt.subplots(1, 3, figsize=(7.16, 2.02), gridspec_kw={"width_ratios": [1.05, 1.05, 0.95], "wspace": 0.30})
    t30 = load_csv("T30_fleet_performance.csv")
    fss = ["FS1", "FS2", "FS3", "FS4"]
    methods = ["F0", "F1", "F1nB", "F2", "F3T3", "F4"]
    labels = ["F0 (B1)", "F1 (P2)", "F1nB", "F2 (jitter)", "F3-T3 (hub)", "F4 (oracle)"]
    colors = ["#64748B", "#DC2626", "#9CA3AF", "#EAB308", "#1D4ED8", "#16A34A"]

    x = np.arange(len(fss))
    w = 0.13
    handles = []
    for panel_idx, (metric, ylabel, title) in enumerate([
        ("peak_Lmin", "Peak 60-s draw (L/min)", "(a) Trunk main peak draw"),
        ("Plow_worst_pct", "Worst low-P time (%)", "(b) Worst-node low pressure"),
    ]):
        ax = axes[panel_idx]
        for j, (m, lbl, col) in enumerate(zip(methods, labels, colors)):
            means, err_lo, err_hi = [], [], []
            for fs in fss:
                r = [row for row in t30 if row["fs"] == fs and row["method"] == m][0]
                mu = float(r[metric + "_mean"])
                lo = float(r[metric + "_lo"])
                hi = float(r[metric + "_hi"])
                means.append(mu)
                err_lo.append(max(0.0, mu - lo))
                err_hi.append(max(0.0, hi - mu))
            bar = ax.bar(x + (j - 2.5) * w, means, width=w, color=col, edgecolor="k", lw=0.35,
                         yerr=[err_lo, err_hi], error_kw={"elinewidth": 0.5, "capsize": 1.2, "capthick": 0.5},
                         label=lbl, zorder=3)
            if panel_idx == 0:
                handles.append(bar)
        ax.set_xticks(x)
        ax.set_xticklabels(fss)
        ax.set_ylabel(ylabel, labelpad=2)
        ax.set_title(title, fontweight="bold", pad=4)
        ax.grid(True, axis="y", ls=":", lw=0.45, alpha=0.6)
        if panel_idx == 0:
            ax.set_ylim(0, 525)
        else:
            ax.set_ylim(0, 2.75)

    # Panel (c): Partial adoption in FS2 (F3-T3)
    ax = axes[2]
    t33 = load_csv("T33_fleet_partial_adoption.csv")
    rows = sorted([r for r in t33 if r["method"] == "F3T3"], key=lambda r: float(r["adopt"]))
    ad = [float(r["adopt"]) * 100.0 for r in rows]
    p_all = [float(r["mean_Plow_pct"]) for r in rows]
    p_coord = [float(r["mean_Plow_coord"]) for r in rows]
    p_greedy = [float(r["mean_Plow_greedy"]) if r["mean_Plow_greedy"] != "NaN" else np.nan for r in rows]

    ax.plot(ad, p_coord, "-o", color="#1D4ED8", lw=1.1, ms=3.5, label="Coordinating")
    ax.plot(ad, p_greedy, "--s", color="#DC2626", lw=1.1, ms=3.3, label="Greedy peers")
    ax.plot(ad, p_all, "-^", color="k", lw=1.0, ms=3.5, label="Whole fleet")
    ax.set_xlabel("Coordinated adoption (%)", labelpad=2)
    ax.set_ylabel("Low-pressure time (%)", labelpad=2)
    ax.set_title("(c) Partial adoption (FS2)", fontweight="bold", pad=4)
    ax.set_xticks([25, 50, 75, 100])
    ax.set_ylim(0.08, 0.28)
    ax.grid(True, ls=":", lw=0.45, alpha=0.6)
    ax.legend(loc="upper right", frameon=True, framealpha=0.92, edgecolor="#CBD5E1", handlelength=1.4, handletextpad=0.3, borderpad=0.25)
    ax.annotate("At 50% adopt, below floor:\ncoord 5.38% vs. greedy 3.73%",
                xy=(50, 0.125), xytext=(69, 0.168), fontsize=5.6, color="#991B1B", ha="center",
                bbox=dict(boxstyle="round,pad=0.2", fc="#FEF2F2", ec="#DC2626", lw=0.5),
                arrowprops=dict(arrowstyle="->", lw=0.55, color="#991B1B"))

    fig.legend(handles, labels, loc="upper center", bbox_to_anchor=(0.35, 1.07), ncol=6,
               frameon=True, framealpha=0.95, edgecolor="#CBD5E1", columnspacing=0.8, handlelength=1.2, handletextpad=0.3, borderpad=0.25)

    save_fig(fig, "fig6_fleet_summary")


def main():
    make_fig3_sensors_and_leak()
    copy_fig4_s1_overlay()
    make_fig5_pareto_ablation_rate()
    make_fig6_fleet_summary()


if __name__ == "__main__":
    main()
