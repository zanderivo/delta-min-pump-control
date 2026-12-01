# Experiment Protocol

## Seeds and freezing
- Tuning seeds 101-110 were used only by `scripts/tune_p2.m` (grid of 18 P2 configurations; selection rule fixed before running; result in `T03_p2_tuning_grid.csv`).
- Evaluation seeds 1-20 are paired: a seed fixes demand heterogeneity, initial level, sensor noise and fault phase for every method.
- Horizon: 24 h evaluated after a 1-h warm-up (simulation starts at 23:00).

## Node scenarios (16)
| ID | Scenario | Spec family |
|---|---|---|
| S1 | Normal two-peak residential demand (D1) | normal demand |
| S2 | +14 L/min step 08:00-12:00 | sudden high demand |
| S3 | Demand x0.35 | low-demand period |
| S4 | Unmetered 3 L/min leak 06:00-18:00 | simulated leakage |
| S5 | Source loss (120 s drawdown) triggered while the pump runs | low source water |
| S5b | Source loss (1800 s drawdown) triggered while the pump is stopped | low source water |
| S6 | Sensor noise x2.5 + 1.5 L/min demand micro-variation | noise / small variation |
| S7 | Demand alternating 4/20 L/min every 300 s | rapid repeated changes |
| S8 | Level transmitter frozen 30 min (while pumping), then invalid 20 min | sensor fault |
| S9 | Loss of prime 1 h while running (source sensor healthy) | dry run |
| S10 | Nightly supply interruption 22:00-04:00 (D2) | intermittent supply |
| C1-C5 | Leak + high demand; leak + low source; demand > pump capacity; source chatter at trip level; outlet meter -1 L/min bias | compound / stress |

## Fleet scenarios
- Supply: FS1 continuous; FS2 nightly interruption with 04:00 refill rush; FS3 main capacity -40 %; FS4 2-h midday outage.
- Connectivity: CS1 healthy; CS2 gateway outage 03:30-06:00; CS3 extra packet loss 10/30/50 %; CS4 20 % of nodes out of gateway range; CS6 one faulty node claiming maximum urgency; CS7 gateway on/off every 5 min.
- Also: Class A downlink, periodic vs event reporting, adoption 25/50/75 %, N = 10/25/50, Ts = 1/5/10 s.

## Campaign sizes
| Stage | Runs | Engine |
|---|---|---|
| Qualification | 4 methods x 16 scenarios x 3 Ts = 192 | Simulink |
| Evaluation | 192 x 20 seeds = 3840 | harness |
| Ablation | 8 variants x 10 scenarios x 20 seeds = 1600 | harness |
| Pareto | 57 fixed bands x 5 scenarios x 20 seeds = 5700 | harness |
| Robustness | 6 variants x 3 methods x 3 scenarios x 20 seeds = 1080 | harness |
| Leak ROC | 6 thresholds x (7 sizes + noise day) x 3 Ts x 20 seeds = 2880 | harness |
| Fleet | core 640 runs; connectivity, adoption, scale and rate studies | fleet harness |

## Statistics
- Mean with a 95 % bootstrap CI (10 000 resamples, fixed seed).
- Paired Wilcoxon signed-rank tests, Holm-adjusted within each (comparison, Ts) family of primary metrics, with rank-biserial effect size.
- % change relative to the baseline with a paired-bootstrap CI.

## Pre-registered hypotheses
H1-H4 (node) and H-F1-H-F7 (fleet) are scored in `T40_hypothesis_scorecard.csv` as supported, partially supported, not supported or adverse. Null and adverse results are reported unchanged.
