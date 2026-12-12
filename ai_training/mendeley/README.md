# Training on external data: Mendeley landslide IoT dataset

**Data:** Pukrongta, Kumkhet, Nilnoree et al. (2025), *Data for: An IoT-Based Multi-Sensor Monitoring System with LoRaWAN for Landslide Early Detection in Risk-Prone Areas*, Mendeley Data, doi:10.17632/9w43sg73bt.1, CC BY 4.0.
The nodes use an ESP32, an MPU6050, a capacitive soil sensor, a raindrop module, an 801S vibration sensor and a DHT22. The data covers 2 field nodes from 13 Mar to 15 Apr 2025, in the `RawData` sheet (40,637 readings).

## Reproduce

```
py -m pip install pandas numpy scikit-learn openpyxl
py python/train_mlr.py Raw_Sensor_Data_Landslide_Monitoring.xlsx --sheet RawData --timeseries --group Name ^
   --tilt-from-xy "Rotation X,Rotation Y" ^
   --rename "Date=created_at,Soil20cm=soil_pct,Raindrop=rain_pct,Vibration=vib_last_60s" ^
   --max-change 3 --source "Pukrongta et al. 2025, Mendeley Data doi:10.17632/9w43sg73bt.1 (CC BY 4.0)" ^
   --version mlr-mendeley-v1
```

How their columns were mapped:

| Their column | SmartSlope field |
|---|---|
| `sqrt(Rotation X² + Rotation Y²)` | `tilt_deg` |
| `Soil20cm` (shallowest probe, closest to yours) | `soil_pct` |
| `Raindrop` (0–90) | `rain_pct` |
| `Vibration` (a per-sample value, not a 60-second count) | `vib_last_60s` |

Readings were paired with the reading from the same node 10 minutes later (±90 s). 27 pairs with a jump over 3° in 10 minutes were removed as sensor glitches.

## Results (31,891 ten-minute pairs)

| | Hold-out (last 20%) | 5-fold time-ordered CV |
|---|---|---|
| No-change baseline MAE | 0.0734° | 0.0754° |
| MLR MAE | 0.0734° | 0.0769° |

The learned coefficients are all close to zero: soil −0.000005, rain −0.00005, vibration −0.0007 (tilt is fixed at 1).
**Verdict: the MLR does not beat the no-change baseline.** The monitored slope was stable during the study. Mean |10-minute change| was 0.075° with rain and 0.075° without rain, so the data contains no movement for a model to learn.

## What this dataset is still useful for

1. **Sensor noise floor.** An MPU6050 tilt reading changes by 0.06° (median), 0.19° (95%) and **0.29° (99%)** over 10 minutes when nothing is moving. A 10-minute change above about 0.3° is therefore unlikely to be noise, which gives you a data-based "movement detected" threshold.
2. **Mounting offset.** Both nodes read about 5.2–5.7° while standing still. Node 2 sat right on the 5° HIGH-RISK line for two weeks. **Zero the MPU6050 at installation** (store a baseline and report tilt relative to it), or a fixed 5° threshold will raise false alarms.
3. **Re-installation jumps.** Both nodes stepped by about 2° after a data gap on 28–31 March. A sudden step after an outage should be flagged as **re-installed or disturbed sensor**, not as a landslide.

## How to report it

> "We trained the 10-minute MLR on an external field dataset (Pukrongta et al., 2025; 31,891 pairs). Because the slope did not move during that study, the model could not beat a no-change baseline (MAE 0.073° vs 0.073°). The dataset was then used to set our movement threshold (0.3°/10 min, the 99th percentile of sensor noise) and to justify zeroing tilt at installation. Forecasting therefore needs data containing movement, which our controlled miniature tests provide."
