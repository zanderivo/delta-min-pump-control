"""Generate full-width vector diagrams (Fig. 1 and Fig. 2) for the IEEE paper.

Compiles standalone TikZ diagrams via Tectonic or pdflatex, tightly crops each PDF to its
rendered ink bounding box (+ 3 pt margin) using PyMuPDF, and writes both
vector PDF and 600 DPI PNG to paper/figures/.
"""
import glob
import os
import shutil
import subprocess
import sys
import tempfile
import pymupdf

HERE = os.path.dirname(os.path.abspath(__file__))
FIG_DIR = os.path.join(HERE, "figures")


def find_latex_compiler():
    exe = shutil.which("tectonic")
    if exe:
        return ("tectonic", exe)
    hits = glob.glob(os.path.join(HERE, "..", "..", ".tools", "**", "tectonic.exe"), recursive=True)
    if hits:
        return ("tectonic", hits[0])
    pdf_exe = shutil.which("pdflatex")
    if pdf_exe:
        return ("pdflatex", pdf_exe)
    sys.exit("Neither tectonic nor pdflatex was found on PATH")


PREAMBLE = r"""\documentclass[10pt]{article}
\usepackage[T1]{fontenc}
\renewcommand{\rmdefault}{ptm}
\usepackage[paperwidth=14in,paperheight=8in,margin=0.25in]{geometry}
\usepackage{amsmath,amssymb}
\usepackage{xcolor}
\usepackage{tikz}
\usetikzlibrary{arrows.meta,positioning,calc}
\pagestyle{empty}
\begin{document}
\noindent
"""

FIG1_BODY = r"""
\begin{tikzpicture}[x=1cm, y=1cm, >=Stealth,
  hdr/.style={font=\fontsize{7.8}{8.8}\selectfont\bfseries, anchor=north west, inner sep=0pt},
  bdy/.style={font=\fontsize{6.8}{8.1}\selectfont, anchor=north west, inner sep=0pt, align=left},
  lbl/.style={font=\fontsize{6.5}{7.3}\selectfont, fill=white, inner sep=1.2pt},
  arr/.style={->, line width=0.75pt, color=black!80}]

\definecolor{slateBorder}{HTML}{475569}
\definecolor{slateHdr}{HTML}{E2E8F0}
\definecolor{slateBody}{HTML}{F8FAFC}

\definecolor{plantBorder}{HTML}{1D4ED8}
\definecolor{plantHdr}{HTML}{DBEAFE}
\definecolor{plantBody}{HTML}{EFF6FF}

\definecolor{sensBorder}{HTML}{047857}
\definecolor{sensHdr}{HTML}{D1FAE5}
\definecolor{sensBody}{HTML}{ECFDF5}

\definecolor{mcuBorder}{HTML}{B45309}
\definecolor{mcuHdr}{HTML}{FEF3C7}
\definecolor{mcuBody}{HTML}{FFFBEB}

\definecolor{evalBorder}{HTML}{A16207}
\definecolor{evalHdr}{HTML}{FEF9C3}
\definecolor{evalBody}{HTML}{FEFCE8}

\definecolor{fleetBorder}{HTML}{4338CA}
\definecolor{fleetHdr}{HTML}{E0E7FF}
\definecolor{fleetBody}{HTML}{EEF2FF}

% Dashed Simulink boundary wrapping Plant, Sensors, MCU, Actuator
\path[draw=black!45, dashed, line width=0.65pt, rounded corners=4pt, fill=black!2]
  (3.32, 2.02) -- (3.32, 4.92) -- (18.62, 4.92) -- (18.62, 2.42) -- (11.78, 2.42) -- (11.78, 0.04) -- (5.05, 0.04) -- (5.05, 2.02) -- cycle;
\node[font=\fontsize{6.8}{7.6}\selectfont\itshape, text=black!65, anchor=north west] at (3.44, 4.88) {node\_system.slx (Simulink subsystems)};

% Box 1: Scenario & Faults (0.00..2.95, y=2.62..4.55)
\fill[slateBody, rounded corners=3pt] (0.00, 2.62) rectangle (2.95, 4.55);
\fill[slateHdr, rounded corners=3pt] (0.00, 4.08) rectangle (2.95, 4.55);
\fill[slateHdr] (0.00, 4.08) rectangle (2.95, 4.25);
\draw[slateBorder, line width=0.8pt, rounded corners=3pt] (0.00, 2.62) rectangle (2.95, 4.55);
\draw[slateBorder!60, line width=0.5pt] (0.00, 4.08) -- (2.95, 4.08);
\node[hdr, text=slateBorder!90!black] at (0.14, 4.44) {Scenario \& Faults};
\node[bdy] at (0.14, 3.95) {Demand $q_{\mathrm{dem}}(t)$\\Unmetered leak $q_\ell$\\Source head $H_s(t)$\\Prime \& sensor faults};

% Box 2: Physical Plant (3.52..7.55, y=2.62..4.55)
\fill[plantBody, rounded corners=3pt] (3.52, 2.62) rectangle (7.55, 4.55);
\fill[plantHdr, rounded corners=3pt] (3.52, 4.08) rectangle (7.55, 4.55);
\fill[plantHdr] (3.52, 4.08) rectangle (7.55, 4.25);
\draw[plantBorder, line width=0.8pt, rounded corners=3pt] (3.52, 2.62) rectangle (7.55, 4.55);
\draw[plantBorder!60, line width=0.5pt] (3.52, 4.08) -- (7.55, 4.08);
\node[hdr, text=plantBorder!90!black] at (3.66, 4.44) {Physical Plant ($dt = 0.1\text{ s}$)};
\node[bdy] at (3.66, 3.95) {Tank $A\,dh/dt = q_{\mathrm{in}} - q_{\mathrm{out}}$\\PKm 60 $H\text{-}Q$ \& system curve\\Wagner availability $\alpha(H_s)$\\Motor $I, P$, overflow/shortage};

% Box 3: Virtual Sensors (8.22..11.82, y=2.62..4.55)
\fill[sensBody, rounded corners=3pt] (8.22, 2.62) rectangle (11.82, 4.55);
\fill[sensHdr, rounded corners=3pt] (8.22, 4.08) rectangle (11.82, 4.55);
\fill[sensHdr] (8.22, 4.08) rectangle (11.82, 4.25);
\draw[sensBorder, line width=0.8pt, rounded corners=3pt] (8.22, 2.62) rectangle (11.82, 4.55);
\draw[sensBorder!60, line width=0.5pt] (8.22, 4.08) -- (11.82, 4.08);
\node[hdr, text=sensBorder!90!black] at (8.36, 4.44) {Virtual Sensors ($T_s$)};
\node[bdy] at (8.36, 3.95) {Signals: $h, q_{\mathrm{in}}, q_{\mathrm{out}}, H_s, I$\\Gaussian noise \& bias\\12-bit ADC + ZOH sampling\\Frozen / invalid fault inject};

% Box 4: Microcontroller (12.50..18.42, y=2.62..4.55, width 5.92 cm)
\fill[mcuBody, rounded corners=3pt] (12.50, 2.62) rectangle (18.42, 4.55);
\fill[mcuHdr, rounded corners=3pt] (12.50, 4.08) rectangle (18.42, 4.55);
\fill[mcuHdr] (12.50, 4.08) rectangle (18.42, 4.25);
\draw[mcuBorder, line width=0.8pt, rounded corners=3pt] (12.50, 2.62) rectangle (18.42, 4.55);
\draw[mcuBorder!60, line width=0.5pt] (12.50, 4.08) -- (18.42, 4.08);
\node[hdr, text=mcuBorder!90!black] at (12.64, 4.44) {Microcontroller ($T_s$ tick, 8 stages)};
\node[bdy] at (12.64, 3.95) {1. Acquire \& validate\\2. Demand EMA \& trend\\3. $O(1)$ leak residual\\4. Source supervision};
\node[bdy] at (15.46, 3.95) {5. Dry-run trip \& latch\\6. Thresholds (B0--B2, P2)\\7. Priority arbitration\\8. Mode FSM \& ops count};

% Row 2 Box 5: Offline Evaluator (0.00..4.55, y=0.16..1.72)
\fill[evalBody, rounded corners=3pt] (0.00, 0.16) rectangle (4.55, 1.72);
\fill[evalHdr, rounded corners=3pt] (0.00, 1.27) rectangle (4.55, 1.72);
\fill[evalHdr] (0.00, 1.27) rectangle (4.55, 1.44);
\draw[evalBorder, line width=0.8pt, rounded corners=3pt] (0.00, 0.16) rectangle (4.55, 1.72);
\draw[evalBorder!60, line width=0.5pt] (0.00, 1.27) -- (4.55, 1.27);
\node[hdr, text=evalBorder!90!black] at (0.14, 1.62) {Offline Evaluator (truth only)};
\node[bdy] at (0.14, 1.15) {Metrics never seen by MCU\\Paired-seed logs \& mass balance\\192/192 Simulink parity check};

% Row 2 Box 6: Actuator & Contactor (5.30..11.48, y=0.16..1.72)
\fill[slateBody, rounded corners=3pt] (5.30, 0.16) rectangle (11.48, 1.72);
\fill[slateHdr, rounded corners=3pt] (5.30, 1.27) rectangle (11.48, 1.72);
\fill[slateHdr] (5.30, 1.27) rectangle (11.48, 1.44);
\draw[slateBorder, line width=0.8pt, rounded corners=3pt] (5.30, 0.16) rectangle (11.48, 1.72);
\draw[slateBorder!60, line width=0.5pt] (5.30, 1.27) -- (11.48, 1.27);
\node[hdr, text=slateBorder!90!black] at (5.44, 1.62) {Actuator \& Contactor};
\node[bdy] at (5.44, 1.15) {ZOH command hold\\1-step contactor delay\\Status feedback (pump\_fb)};
\node[bdy] at (8.72, 1.15) {Outputs to plant:\\Contactor ON/OFF\\VFD speed (B2 only)};

% Row 2 Box 7: Fleet Coordination L2 (12.50..18.42, y=0.16..1.72)
\fill[fleetBody, rounded corners=3pt] (12.50, 0.16) rectangle (18.42, 1.72);
\fill[fleetHdr, rounded corners=3pt] (12.50, 1.27) rectangle (18.42, 1.72);
\fill[fleetHdr] (12.50, 1.27) rectangle (18.42, 1.44);
\draw[fleetBorder, line width=0.8pt, rounded corners=3pt] (12.50, 0.16) rectangle (18.42, 1.72);
\draw[fleetBorder!60, line width=0.5pt] (12.50, 1.27) -- (18.42, 1.27);
\node[hdr, text=fleetBorder!90!black] at (12.64, 1.62) {Fleet Coordination Layer (L2)};
\node[bdy] at (12.64, 1.15) {Permits non-emergency starts only (invariants I1--I4)\\Tiers: T3 Hub / T2 Mesh / T1 Auto / T0 Standalone\\Event-triggered LoRa radio (AS923-3, 1\% duty cap)};

% Row 1 orthogonal forward arrows
\draw[arr] (2.95, 3.58) -- (3.52, 3.58);
\draw[arr] (7.55, 3.58) -- (8.22, 3.58);
\node[lbl] at (7.885, 3.84) {$y(t)$};
\draw[arr] (11.82, 3.58) -- (12.50, 3.58);
\node[lbl] at (12.16, 3.84) {$u[k]$};

% Plant -> Offline Evaluator
\draw[arr] (3.98, 2.62) -- (3.98, 1.72);
\node[lbl] at (3.98, 2.18) {true signals};

% Actuator -> Plant
\draw[arr] (6.45, 1.72) -- (6.45, 2.62);
\node[lbl] at (6.45, 2.18) {on/off, speed};

% Actuator -> Virtual Sensors
\draw[arr] (9.25, 1.72) -- (9.25, 2.62);
\node[lbl] at (9.25, 2.18) {pump\_fb};

% MCU -> Actuator
\draw[arr] (13.65, 2.62) -- (13.65, 2.22) -- (10.75, 2.22) -- (10.75, 1.72);
\node[lbl] at (12.30, 2.22) {$\mathrm{cmd}[k]$, speed};

% MCU <-> Fleet Coordination
\draw[arr] (15.20, 2.62) -- (15.20, 1.72);
\node[lbl] at (15.20, 2.18) {STATUS};
\draw[arr] (17.10, 1.72) -- (17.10, 2.62);
\node[lbl] at (17.10, 2.18) {permit};

\end{tikzpicture}
"""

FIG2_BODY = r"""
\begin{tikzpicture}[x=1cm, y=1cm, >=Stealth,
  st/.style={font=\fontsize{7.4}{8.2}\selectfont\bfseries, align=center},
  sub/.style={font=\fontsize{6.4}{7.2}\selectfont, align=center},
  tr/.style={font=\fontsize{6.5}{7.3}\selectfont, fill=white, inner sep=1.2pt},
  arr/.style={->, line width=0.75pt, color=black!80},
  darr/.style={->, densely dashed, line width=0.65pt, color=black!55}]

\definecolor{nomBg}{HTML}{F0F9FF}
\definecolor{nomBorder}{HTML}{0284C7}
\definecolor{fltBg}{HTML}{FFF1F2}
\definecolor{fltBorder}{HTML}{E11D48}

\definecolor{initFill}{HTML}{F1F5F9}
\definecolor{initEdge}{HTML}{475569}
\definecolor{normFill}{HTML}{DBEAFE}
\definecolor{normEdge}{HTML}{1D4ED8}
\definecolor{highFill}{HTML}{E0F2FE}
\definecolor{highEdge}{HTML}{0369A1}
\definecolor{saveFill}{HTML}{CCFBF1}
\definecolor{saveEdge}{HTML}{0F766E}
\definecolor{defFill}{HTML}{E0E7FF}
\definecolor{defEdge}{HTML}{4338CA}

\definecolor{leakFill}{HTML}{FEF3C7}
\definecolor{leakEdge}{HTML}{B45309}
\definecolor{srcFill}{HTML}{FFEDD5}
\definecolor{srcEdge}{HTML}{C2410C}
\definecolor{dryFill}{HTML}{FEE2E2}
\definecolor{dryEdge}{HTML}{B91C1C}
\definecolor{senFill}{HTML}{FFE4E6}
\definecolor{senEdge}{HTML}{9F1239}

% Band 1: Nominal & Fleet Modes (x=0..18.0, y=3.20..5.42)
\fill[nomBg, rounded corners=4pt] (0.00, 3.20) rectangle (18.00, 5.42);
\draw[nomBorder!60, line width=0.7pt, rounded corners=4pt] (0.00, 3.20) rectangle (18.00, 5.42);
\node[font=\fontsize{6.8}{7.6}\selectfont\itshape, text=nomBorder!90!black, anchor=north west] at (0.14, 5.37) {Nominal \& Fleet Scheduling States};

% INIT pill
\fill[initFill, rounded corners=7pt] (0.28, 3.86) rectangle (2.22, 4.70);
\draw[initEdge, line width=0.85pt, rounded corners=7pt] (0.28, 3.86) rectangle (2.22, 4.70);
\node[st, text=initEdge!85!black] at (1.25, 4.39) {INIT};
\node[sub, text=black!75] at (1.25, 4.07) {Warm-up};

% NORMAL pill
\fill[normFill, rounded corners=7pt] (3.12, 3.81) rectangle (5.68, 4.75);
\draw[normEdge, line width=0.95pt, rounded corners=7pt] (3.12, 3.81) rectangle (5.68, 4.75);
\node[st, text=normEdge!90!black] at (4.40, 4.40) {NORMAL};
\node[sub, text=black!75] at (4.40, 4.06) {Default cycling};

% Stacked demand modes (8.20..11.55)
% HIGH DEMAND
\fill[highFill, rounded corners=7pt] (8.20, 4.42) rectangle (11.55, 5.22);
\draw[highEdge, line width=0.85pt, rounded corners=7pt] (8.20, 4.42) rectangle (11.55, 5.22);
\node[st, text=highEdge!90!black] at (9.875, 4.94) {HIGH DEMAND};
\node[sub, text=black!75] at (9.875, 4.62) {Elevated reserve};

% ENERGY SAVING
\fill[saveFill, rounded corners=7pt] (8.20, 3.34) rectangle (11.55, 4.14);
\draw[saveEdge, line width=0.85pt, rounded corners=7pt] (8.20, 3.34) rectangle (11.55, 4.14);
\node[st, text=saveEdge!90!black] at (9.875, 3.86) {ENERGY SAVING};
\node[sub, text=black!75] at (9.875, 3.54) {Wide quiet band};

% DEFERRED
\fill[defFill, rounded corners=7pt] (14.45, 3.81) rectangle (17.75, 4.75);
\draw[defEdge, line width=0.85pt, rounded corners=7pt] (14.45, 3.81) rectangle (17.75, 4.75);
\node[st, text=defEdge!90!black] at (16.10, 4.40) {DEFERRED};
\node[sub, text=black!75] at (16.10, 4.06) {Fleet L2 permit wait};

% Arrows inside Band 1
\draw[arr] (2.22, 4.28) -- (3.12, 4.28);
\node[tr] at (2.67, 4.50) {60 s};

% NORMAL <-> HIGH DEMAND
\draw[<->, line width=0.75pt, color=black!80] (5.68, 4.50) -- (6.35, 4.50) -- (6.35, 4.82) -- (8.20, 4.82);
\node[tr] at (7.02, 5.02) {$q_{\mathrm{slow}} \ge 15$};

% NORMAL <-> ENERGY SAVING
\draw[<->, line width=0.75pt, color=black!80] (5.68, 4.06) -- (6.35, 4.06) -- (6.35, 3.74) -- (8.20, 3.74);
\node[tr] at (7.02, 3.53) {$q_{\mathrm{slow}} \le 3.5$};

% Nominal band <-> DEFERRED
\draw[arr] (11.55, 4.56) -- (14.45, 4.56);
\node[tr] at (13.00, 4.78) {want \& $\sim$permit};
\draw[arr] (14.45, 4.00) -- (11.55, 4.00);
\node[tr] at (13.00, 3.75) {permit $|$ $T_{\mathrm{def}}$ $|$ $h \le 0.65$};

% Fault trigger bus OUTSIDE Band 2 in clean white corridor y=2.12..3.20
\draw[line width=0.75pt, color=black!80] (9.00, 3.20) -- (9.00, 2.86);
\node[font=\fontsize{6.5}{7.3}\selectfont, fill=white, inner sep=1pt, anchor=west] at (9.12, 3.03) {From any active state};
\draw[line width=0.75pt, color=black!80] (2.25, 2.86) -- (15.75, 2.86);

% Band 2: Protection & Fault States (x=0..18.0, y=0.62..2.06)
\fill[fltBg, rounded corners=4pt] (0.00, 0.62) rectangle (18.00, 2.06);
\draw[fltBorder!70, dashed, line width=0.75pt, rounded corners=4pt] (0.00, 0.62) rectangle (18.00, 2.06);
\node[font=\fontsize{6.8}{7.6}\selectfont\itshape, text=fltBorder!90!black, anchor=north west] at (0.14, 2.00) {Fault Modes};
\node[font=\fontsize{6.5}{7.3}\selectfont\itshape, text=fltBorder!80!black, anchor=north west] at (2.48, 2.00) {(independent latches)};

% Vertical drop arrows into fault cards, trigger badges cleanly at y=2.45 (outside Band 2!)
% Card 1: LEAK WARNING
\fill[leakFill, rounded corners=6pt] (0.20, 0.74) rectangle (4.30, 1.60);
\draw[leakEdge, line width=0.85pt, rounded corners=6pt] (0.20, 0.74) rectangle (4.30, 1.60);
\node[st, text=leakEdge!90!black] at (2.25, 1.33) {LEAK WARNING};
\node[sub, text=black!80] at (2.25, 0.96) {Clear: $R_k \le 0.8$ L/min (30 s)};
\draw[arr] (2.25, 2.86) -- (2.25, 1.60);
\node[tr] at (2.25, 2.46) {$R_k \ge 1.5$ L/min (60 s)};

% Card 2: LOW SOURCE
\fill[srcFill, rounded corners=6pt] (4.70, 0.74) rectangle (8.80, 1.60);
\draw[srcEdge, line width=0.85pt, rounded corners=6pt] (4.70, 0.74) rectangle (8.80, 1.60);
\node[st, text=srcEdge!90!black] at (6.75, 1.33) {LOW SOURCE};
\node[sub, text=black!80] at (6.75, 0.96) {Clear: $H_s \ge H_{\mathrm{rst}}$ (30 s)};
\draw[arr] (6.75, 2.86) -- (6.75, 1.60);
\node[tr] at (6.75, 2.46) {$H_s < H_{\mathrm{dry}}$};

% Card 3: DRY-RUN PROT.
\fill[dryFill, rounded corners=6pt] (9.20, 0.74) rectangle (13.30, 1.60);
\draw[dryEdge, line width=0.85pt, rounded corners=6pt] (9.20, 0.74) rectangle (13.30, 1.60);
\node[st, text=dryEdge!90!black] at (11.25, 1.33) {DRY-RUN PROT.};
\node[sub, text=black!80] at (11.25, 0.96) {Clear: reset or 600 s retry};
\draw[arr] (11.25, 2.86) -- (11.25, 1.60);
\node[tr] at (11.25, 2.46) {$q_{\mathrm{in}}<5$ \& $I<0.6\,I_{\mathrm{exp}}$ (10 s)};

% Card 4: SENSOR FAULT
\fill[senFill, rounded corners=6pt] (13.70, 0.74) rectangle (17.80, 1.60);
\draw[senEdge, line width=0.85pt, rounded corners=6pt] (13.70, 0.74) rectangle (17.80, 1.60);
\node[st, text=senEdge!90!black] at (15.75, 1.33) {SENSOR FAULT};
\node[sub, text=black!80] at (15.75, 0.96) {Clear: valid signal (30 s)};
\draw[arr] (15.75, 2.86) -- (15.75, 1.60);
\node[tr] at (15.75, 2.46) {invalid or stale (30 s)};

% Priority footer bar (0.00..18.00, y=0.04..0.46)
\fill[initFill, rounded corners=3pt] (0.00, 0.04) rectangle (18.00, 0.46);
\draw[initEdge!55, line width=0.6pt, rounded corners=3pt] (0.00, 0.04) rectangle (18.00, 0.46);
\node[font=\fontsize{6.9}{7.8}\selectfont, text=black!85] at (9.00, 0.25)
  {\textbf{Display priority:} SENSOR FAULT $>$ DRY-RUN $>$ LOW SOURCE $>$ LEAK $>$ DEFERRED $>$ Demand modes (concurrent faults logged)};

\end{tikzpicture}
"""


def compile_and_export(name, body, compiler):
    kind, exe = compiler
    os.makedirs(FIG_DIR, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        tex_path = os.path.join(tmp, name + ".tex")
        with open(tex_path, "w", encoding="utf-8") as f:
            f.write(PREAMBLE + body + "\n\\end{document}\n")
        cmd = [exe, tex_path] if kind == "tectonic" else [exe, "-interaction=nonstopmode", "-halt-on-error", tex_path]
        res = subprocess.run(cmd, cwd=tmp, capture_output=True, text=True, encoding="utf-8", errors="replace")
        if res.returncode != 0:
            print(res.stdout + res.stderr)
            sys.exit(res.returncode)
        raw_pdf = os.path.join(tmp, name + ".pdf")
        doc = pymupdf.open(raw_pdf)
        page = doc[0]
        bbox = pymupdf.Rect()
        for d in page.get_drawings():
            bbox |= d["rect"]
        for b in page.get_text("blocks"):
            bbox |= pymupdf.Rect(b[:4])
        margin = 3.0
        bbox = pymupdf.Rect(bbox.x0 - margin, bbox.y0 - margin, bbox.x1 + margin, bbox.y1 + margin)
        page.set_cropbox(bbox)

        out_pdf = os.path.join(FIG_DIR, name + ".pdf")
        out_png = os.path.join(FIG_DIR, name + ".png")
        doc.save(out_pdf)
        pix = page.get_pixmap(dpi=600)
        pix.save(out_png)
        doc.close()
        print(f"Exported {name}: {bbox.width:.1f} x {bbox.height:.1f} pt ({bbox.width/72:.2f} x {bbox.height/72:.2f} in)")


def main():
    compiler = find_latex_compiler()
    compile_and_export("fig1_system_block_diagram", FIG1_BODY, compiler)
    compile_and_export("fig2_operating_mode_fsm", FIG2_BODY, compiler)


if __name__ == "__main__":
    main()
