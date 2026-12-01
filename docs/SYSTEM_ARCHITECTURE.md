# System Architecture

## 1. Layers

| Layer | Scope | Engine | Role |
|---|---|---|---|
| L1 node | One building: roof tank, booster pump, sensors, microcontroller | `models/node_system.slx` (qualification) and `harness/run_node_batch.m` (Monte Carlo); same functions | Single-node core |
| L2 fleet | N buildings on one trunk main, radio network, tiered coordination | `harness/run_fleet_batch.m` | Extension: universalizable (Kantian) coordination with standalone fallback |

Simulink and the harness call the same MATLAB functions (`src/node/*.m`). Table `T05_simulink_harness_equivalence.csv` shows they produce identical command, alarm and mode sequences on all 192 qualification cases.

## 2. Node model (`node_system.slx`)

| Subsystem | Rate | Content | Source |
|---|---|---|---|
| Scenario | dt = 0.1 s | Demand, leak, source head, loss of prime, reset, clock (truth only) | `scenario_signals.m` |
| Plant | dt | Fault injector; tank mass balance; pump H-Q curve with system curve; first-order flow build-up (exact discretisation); pressure-driven availability; motor current and power; overflow and shortage | `plant_node_step.m`, `fault_inject.m`, `pump_flow.m` |
| Sensors | Ts | Gaussian noise, bias, 12-bit ADC, frozen and invalid transmitter faults | `sensors_node.m` |
| Processor | Ts | One microcontroller tick (MATLAB Function block) | `processor_step.m` |
| Actuator | dt | Zero-order hold of the command; one-step contactor delay; status feedback | Rate Transition + Unit Delay |
| Logging | dt / Ts | Plant-rate and tick-rate logs; metrics are computed offline by `evaluate_node_trace.m` | To Workspace |

Governing relations:
- Storage: `A dh/dt = (q_in - q_served - q_leak - q_overflow) / 60000` (h in m, q in L/min).
- Pump: `H_p(Q, n) = H0 n^2 - c1 n Q - c2 Q^2` (datasheet fit, D5); system: `H_sys = H_lift + h - H_s + k Q^2`; operating point solved in closed form.
- Availability: `q = q_pump sqrt((H_s - P0)/(Pf - P0))`, clipped to [0, 1] (Wagner-type pressure-outflow relation).
- Leak residual: `R = [sum(q_in - q_out) dt - A (h_k - h_{k-N})] / W`, computed O(1) with a running sum (equal to the O(N) window sum, `T00_unit_tests.csv`).

## 3. Processor tick (all methods)

1. Acquire and validate: range, validity flag, stale (frozen) detection.
2. Demand estimation: fast and slow causal EMA, bounded trend.
3. Leak supervision: windowed water-balance residual, confirmation and clear timers; blocked while the level sensor is faulty.
4. Source supervision: trip below `H_dry`, restart above `H_rst` held 30 s; causal source-slope estimate.
5. Dry-run supervision: low flow and motor underload after a start-up grace; latched, reset by operator or 600-s retry.
6. Thresholds: fixed (B0, B1) or P2 (components A, B, C and leak gating).
7. Arbitration: protection > emergency refill > coordination permit (bounded) > hysteresis/PI with dwell.
8. Mode FSM, hold outputs, count operations.

## 4. Methods

| ID | Description |
|---|---|
| B0 | Conventional fixed-threshold ON/OFF (0.80/1.50 m), high-level stop, dwell. No supervision. |
| B1 | B0 plus the full supervisor (sensor validation, leak, low source, dry run). Fair, safety-matched baseline. |
| B2 | Existing improved method: PI level loop on a variable-speed pump (sleep/wake band), same supervisor. Gives IAE/ISE. |
| P2 | Proposed: B1 plus (A) demand-trend reserve threshold with reserve-shifted band, (B) source-aware pre-fill (predicted source loss or known supply-off schedule), (C) rate-limited threshold motion, and leak gating. |

## 5. Fleet layer

- Trunk main: `P_i = H_s - sum_{k<=i} r_seg Q_k^2`, where `Q_k` is the pump flow drawn downstream of segment k. The main is sized for N (same capacity per building).
- Every node runs the full standalone controller. Coordination supplies only a permit for non-emergency starts.

| Tier | Information | Rule |
|---|---|---|
| T3 hub | LoRaWAN-style star; gateway at the DMA inlet with a bulk flow meter | Gateway grants starts within the main capacity in urgency order; GRANT bitmap with a 30-s TTL |
| T2 mesh | Meshtastic-style managed flood, hop limit 3 | A node starts if its urgency rank among fresh pending peers is below the free capacity it infers from peer pump states |
| T1 autonomous | Own inlet-pressure sensor only | Infers running pumps from pressure; slot lottery with p = w * free / N |
| T0 standalone | Nothing | P2 alone |

Safety invariants, checked in every fleet run:
- I1: protection and emergency refill are local and override every tier.
- I2: a start is deferred for at most 1800 s, and never while h <= 0.65 m.
- I3: stale data drops the node one tier.
- I4: tier changes use hysteresis.

The rule is universalizable: each node's permitted start rate is the rate that keeps the main within capacity if every node in the same situation applies the same rule (Roemer's Kantian optimization applied to pump duty).

## 6. Data provenance

See `data/PROVENANCE.md`. All external data is frozen in `data/`, and every assumption is labelled in `results/tables/T01_parameters.csv`.
