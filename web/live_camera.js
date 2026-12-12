// SmartSlope camera decision rules (pure functions – also loaded by the Node tests).
// Decision inputs are capture timestamps, never browser receipt time.

// Hazards a photo can show. close: true means a confident photo closes the road on its own.
var CAMERA_HAZARDS = {
  slide:         { name: 'LANDSLIDE',            close: true, text: 'a LANDSLIDE on the slope' },
  debris_flow:   { name: 'LANDSLIDE + FLOOD',    close: true, text: 'a LANDSLIDE with FLOOD water (debris flow)' },
  flood:         { name: 'FLOOD',                close: true, text: 'a FLOOD on the road' },
  rockfall:      { name: 'ROCKFALL',             close: true, text: 'ROCKS FALLEN on the road' },
  earthquake:    { name: 'EARTHQUAKE DAMAGE',    close: true, text: 'EARTHQUAKE damage (ground cracks / shaking)' },
  road_collapse: { name: 'ROAD COLLAPSE',        close: true, text: 'the ROAD CRACKED or COLLAPSED' },
  tsunami:       { name: 'TSUNAMI / SURGE',      close: true, text: 'a TSUNAMI or water surge' },
  fallen_tree:   { name: 'FALLEN TREE',          close: true, text: 'a FALLEN TREE blocking the road' },
  wildfire:      { name: 'FIRE / SMOKE',         close: true, text: 'FIRE or heavy SMOKE near the road' }
};

// Most serious first – the main hazard of a photo that shows several at once.
var HAZARD_ORDER = ['tsunami', 'debris_flow', 'slide', 'earthquake', 'road_collapse', 'flood', 'rockfall', 'wildfire', 'fallen_tree'];
// Hazards that always come together with another one in the 3D twin (an earthquake that triggers a slide, etc.).
function hazardList(vision){
  var seen = {}, out = [];
  [vision && vision.situation].concat(vision && Array.isArray(vision.also) ? vision.also : []).forEach(function(h){
    if (CAMERA_HAZARDS[h] && !seen[h]){ seen[h] = true; out.push(h); } });
  if (seen.debris_flow){ if (!seen.slide) out.push('slide'); if (!seen.flood) out.push('flood'); }
  return out.sort(function(a, b){ return HAZARD_ORDER.indexOf(a) - HAZARD_ORDER.indexOf(b); });
}
function hazardNames(list){
  var out = [];
  (list || []).forEach(function(h){ if (CAMERA_HAZARDS[h]) CAMERA_HAZARDS[h].name.split(' + ').forEach(function(n){ if (out.indexOf(n) < 0) out.push(n); }); });
  return out.join(' + ');
}

// Weather a photo can show. rain = streak strength in the 3D twin; warn = camera WARNING on its own.
var CAMERA_WEATHER = {
  clear:      { name: 'Clear',      rain: 0,   cloud: 0,   warn: '' },
  cloudy:     { name: 'Cloudy',     rain: 0,   cloud: .3,  warn: '' },
  drizzle:    { name: 'Drizzle',    rain: .14, cloud: .3,  warn: '' },
  rain:       { name: 'Rain',       rain: .48, cloud: .5,  warn: '' },
  heavy_rain: { name: 'Heavy rain', rain: .85, cloud: .8,  warn: 'Heavy rain seen by the camera' },
  storm:      { name: 'Storm',      rain: 1,   cloud: 1,   warn: 'Thunderstorm seen by the camera' },
  fog:        { name: 'Fog',        rain: 0,   cloud: .4,  warn: 'Fog – poor visibility on the road' }
};

// Older bridge versions used dry / overcast.
function cameraWeather(w){
  var k = w === 'dry' ? 'clear' : w === 'overcast' ? 'cloudy' : w;
  return CAMERA_WEATHER[k] ? k : '';
}

function cameraFresh(ts, now){return Number.isFinite(ts)&&now-ts>=-30000&&now-ts<=45000;}
// A HAZARD seen in a photo stays valid longer (AI answers can take 10–60 s, and a landslide does not stop
// mattering after 45 s). Clearing / reopening still needs a fresh photo (cameraFresh).
var CAMERA_HAZARD_VALID_MS = 180000;
function cameraHazardFresh(ts, now){return Number.isFinite(ts)&&now-ts>=-30000&&now-ts<=CAMERA_HAZARD_VALID_MS;}

// Backwards-compatible: returns the hazard key that closes the road, or ''.
function cameraDecision(vision, sensor, at, sensorAt){
  return cameraAssess(vision, sensor, at, sensorAt).hazard;
}

// Full assessment of one photo (+ the sensor reading closest in time).
// status: pending | error | unrelated | uncertain | ok
// level:  HIGH_RISK (road closed) | WARNING | NORMAL | ''   (camera's own opinion)
function cameraAssess(vision, sensor, at, sensorAt){
  var r = { status: 'pending', hazard: '', hazards: [], possible: '', level: '', weather: '', rainK: 0, cloudK: 0,
            crack: false, runoff: false, people: -1, vehicles: -1, banner: null, reasons: [] };
  var add = function(st, txt){ r.reasons.push({ st: st, txt: txt }); };
  if (!vision){ add('info', 'Photo received – waiting for the AI check'); return r; }
  if (vision.error){
    r.status = 'error';
    r.banner = { kind: 'err', title: 'AI check unavailable', text: 'The photo could not be checked (' + vision.error + '). Sensors still protect the slope – check the Gemini key, quota and network.' };
    add('warn', 'Camera AI check unavailable');
    return r;
  }
  if (vision.relevant !== true){
    r.status = 'unrelated';
    r.banner = { kind: 'err', title: 'Unrelated image', text: 'This photo does not show the monitored slope or road. The camera may be blocked, moved, covered or tampered with. It cannot close or reopen the road – check the camera on site.' };
    add('warn', 'Camera photo is unrelated to the slope – check the camera');
    return r;
  }
  r.status = 'ok';
  r.level = 'NORMAL';
  r.weather = cameraWeather(vision.weather);
  var W = CAMERA_WEATHER[r.weather];
  if (W){ r.rainK = W.rain; r.cloudK = W.cloud; }
  r.crack = vision.surface_crack_or_shift === true;
  r.runoff = vision.mud_runoff_detected === true;
  r.people = Number.isInteger(vision.people_count) ? vision.people_count : -1;
  r.vehicles = Number.isInteger(vision.vehicle_count) ? vision.vehicle_count : -1;
  var conf = vision.confidence === 'low' || vision.confidence === 'medium' || vision.confidence === 'high' ? vision.confidence : 'medium';
  var warn = function(txt){ if (r.level !== 'HIGH_RISK') r.level = 'WARNING'; add('warn', txt); };

  // 1. Hazard(s) named by the photo itself – situation is the main one, also[] lists others seen at the same time.
  var list = hazardList(vision), H = list.length ? CAMERA_HAZARDS[list[0]] : null;
  if (H){
    if (conf === 'low'){
      r.possible = list[0];
      r.status = 'uncertain';
      r.banner = { kind: 'warn', title: 'Possible ' + hazardNames(list).toLowerCase() + ' – verify', text: 'The AI is not sure. The road is NOT closed by this photo alone; send someone to check, or wait for sensors to confirm.' };
      warn('Camera: possible ' + hazardNames(list).toLowerCase() + ' (low confidence) – verify on site');
    } else {
      r.hazards = list; r.hazard = list[0];
      r.level = 'HIGH_RISK';
      add('high', 'Camera photo shows ' + list.map(function(h){ return CAMERA_HAZARDS[h].text; }).filter(function(t, i, a){ return a.indexOf(t) === i; }).slice(0, 3).join(' + '));
    }
  } else if (vision.situation === 'uncertain'){
    r.status = 'uncertain';
    r.banner = { kind: 'warn', title: 'Photo unclear', text: 'The camera view is blurred, dark or blocked, so the slope cannot be judged. Clean the lens or check on site.' };
    warn('Camera view unclear – cannot judge the slope');
  }

  // 2. Photo + sensor combinations (both must be within 15 s of each other).
  var together = Number.isFinite(sensorAt) && Math.abs(at - sensorAt) <= 15000;
  var tilt = sensor && Number.isFinite(sensor.tilt) ? Math.abs(sensor.tilt) : NaN;
  var rain = sensor ? sensor.rain : null, vib = sensor ? sensor.vib : null;
  if (!r.hazard && together){
    if (r.crack && vib >= 80 && tilt >= 5){ r.hazard = 'earthquake'; r.hazards = ['earthquake', 'slide']; r.level = 'HIGH_RISK'; add('high', 'Crack seen + strong vibration ' + vib + '/60 s + tilt ' + tilt.toFixed(1) + '° → earthquake-triggered landslide'); }
    else if (r.crack && vib >= 80){ r.hazard = 'earthquake'; r.level = 'HIGH_RISK'; add('high', 'Crack seen by the camera + strong vibration ' + vib + '/60 s → earthquake damage'); }
    else if (r.crack && tilt >= 5){ r.hazard = 'slide'; r.level = 'HIGH_RISK'; add('high', 'Crack seen by the camera + tilt ' + tilt.toFixed(1) + '° → landslide'); }
    else if (r.runoff && rain >= 70 && vib >= 80){ r.hazard = 'slide'; r.level = 'HIGH_RISK'; add('high', 'Mud runoff seen + heavy rain ' + rain + '% + vibration ' + vib + ' → landslide'); }
  }
  if (r.hazard && !r.hazards.length) r.hazards = [r.hazard];
  if (r.hazard && r.possible){ r.possible = ''; r.status = 'ok'; r.banner = null; }

  // 3. Single cues that only warn.
  if (!r.hazard){
    if (r.crack) warn('Crack / ground shift seen – watching tilt');
    if (r.runoff) warn('Muddy water running off the slope');
    if (W && W.warn) warn(W.warn);
  }

  // 4. People and vehicles in the danger zone.
  if (r.hazard && (r.people > 0 || r.vehicles > 0)){
    add('high', [r.people > 0 ? r.people + (r.people === 1 ? ' person' : ' people') : '', r.vehicles > 0 ? r.vehicles + (r.vehicles === 1 ? ' vehicle' : ' vehicles') : '']
      .filter(Boolean).join(' and ') + ' in the danger zone – clear the road now');
  }
  if (r.hazard){
    r.banner = { kind: 'hz', title: hazardNames(r.hazards) + ' – road closed', text: 'Barrier down and traffic light red until a clear photo from the camera confirms it is safe.' };
  } else if (!r.banner && W && W.warn){
    r.banner = { kind: 'warn', title: W.name, text: r.weather === 'fog' ? 'Low visibility – drivers should slow down. The road stays open unless sensors or the camera see a hazard.' : 'Watch the slope closely – heavy rain raises landslide risk. The road stays open unless sensors or the camera see a hazard.' };
  } else if (!r.banner && (r.crack || r.runoff)){
    r.banner = { kind: 'warn', title: r.crack ? 'Crack / ground shift seen' : 'Muddy runoff seen', text: 'Early warning only. The road closes automatically if tilt, vibration or rain sensors confirm it within 15 s.' };
  }
  if (r.status === 'ok' && r.level === 'NORMAL' && !r.hazard){
    add('ok', 'Camera: no hazard visible' + (W && r.weather !== 'clear' ? ' · ' + W.name.toLowerCase() : ''));
  }
  return r;
}

// A photo may reopen the road only when it is relevant, confident, shows nothing hazardous and no cracks / runoff.
function cameraAllClear(vision){
  return !!vision && vision.relevant === true && vision.situation === 'clear' && vision.confidence !== 'low' &&
    vision.surface_crack_or_shift !== true && vision.mud_runoff_detected !== true;
}
