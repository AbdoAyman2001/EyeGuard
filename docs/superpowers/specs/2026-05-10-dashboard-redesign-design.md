# Saher Dashboard Redesign — Design Spec

## Overview

Redesign the Saher drowsiness detection dashboard (`dashboard.html`) with a clean minimal dark UI, optimized for mobile phone viewing. Arabic RTL layout. Single-file HTML served by Flask.

## Design Decisions

- **Style**: Clean minimal (Apple-inspired dark UI) — soft surfaces, subtle borders, rounded cards
- **Live tab layout**: Stream-dominant — large video stream with compact stats below
- **Navigation**: 4 tabs — مباشر (Live), الجلسات (Sessions), التحكم (Controls), الإعدادات (Settings)
- **Language**: Arabic RTL with LTR for numeric values (EAR, MAR, timestamps)
- **New feature**: Emergency contacts list (multiple numbers, SMS + call on microsleep)

## Color Palette

| Token | Value | Usage |
|-------|-------|-------|
| `--bg` | `#111116` | Page background |
| `--surface` | `#1c1c22` | Card backgrounds |
| `--surface2` | `#252530` | Input fields, nested elements |
| `--border` | `#2a2a33` | Card borders |
| `--accent` | `#00aaff` | Primary accent, active tab, links |
| `--ok` | `#4ade80` | Awake state, success |
| `--warning` | `#ff9500` | Drowsy state |
| `--critical` | `#ff3b30` | Microsleep, danger, emergency |
| `--text` | `#e0e0e0` | Primary text |
| `--text-dim` | `#666` | Labels, secondary text |

## Tab 1: مباشر (Live)

The primary screen. Shows real-time camera feed and detection metrics.

### Layout (top to bottom)

1. **Top bar**: "ساهر" title (right) + status badge (left)
   - Badge shows: مستيقظ (green), نعسان (orange, blinking dot), خطر! (red, fast blinking dot)
2. **Video stream**: Large, 16:9 aspect ratio, rounded corners (14px), `<img>` tag pointing to `/api/stream`
   - FPS badge overlay (top-left corner)
   - "لا يوجد وجه" overlay when no face detected (centered, red)
3. **Stats row**: 3 equal cards in a grid
   - EAR (tabular-nums, 3 decimals)
   - MAR (tabular-nums, 3 decimals)
   - تثاؤب (yawn count)
4. **Eye state card**: Full-width card with:
   - Label "حالة العين" + current state text (colored by severity)
   - Progress bar showing `closed_frames / ear_consec_frames` ratio
   - Frame counter text (e.g., "1 / 8 frames")

### Alarm States

- **Warning (نعسان)**: Orange status badge with blinking dot, video border turns orange, progress bar orange
- **Critical (خطر!)**: Red status badge with fast-blinking dot, video border turns red, full red background tint, "استيقظ!" overlay on video, "جاري إرسال تنبيه الطوارئ..." subtitle
- **Web Audio**: Browser plays warning/critical beep sounds (same as current implementation)

## Tab 2: الجلسات (Sessions)

### Session List View

- Page title "الجلسات"
- Cards for each session showing:
  - Session number + date
  - Colored dot summary: orange (drowsy count), red (microsleep count), blue (yawn count)
- Tap a card to see session detail

### Session Detail View

- Back link "→ رجوع"
- Session title
- Event list with colored right-border:
  - Orange border = drowsy event (shows EAR, MAR values)
  - Red border = microsleep event (shows EAR, frame count)
  - Blue border = yawn event (shows MAR value)
  - Each event shows timestamp

## Tab 3: التحكم (Controls)

Three grouped sections:

### Alarm Test

- Toggle buttons: تحذير (warning) / حرج (critical)
- Duration slider with label (1-10 seconds)
- "تشغيل المنبه" button (orange)

### Reset Counters

- Description text
- "إعادة تعيين" button (red) with confirmation dialog

### Daily Stats

- Table with columns: التاريخ, نعاس, نوم, تثاؤب
- Colored values: orange for drowsy, red for microsleep
- Fetched from `/api/stats/daily`

## Tab 4: الإعدادات (Settings)

Grouped sections with blue section headers:

### 1. معلومات السائق (Driver Info)

- Driver name input (text)

### 2. جهات اتصال الطوارئ (Emergency Contacts) — NEW

Red-bordered card with 🚨 icon. This is a new feature.

**Contact list**:
- Each contact shows: avatar circle (first letter), name, phone number
- Edit (✏️) and delete (🗑) buttons per contact
- "+ إضافة جهة اتصال" dashed button at bottom

**Add/Edit modal**:
- Name input
- Phone number input (LTR, +20 format)
- Cancel / إضافة buttons

**Data storage**: Contacts stored in `config.json` as array:
```json
{
  "emergency_contacts": [
    {"name": "أحمد محمد", "phone": "+201102423810"},
    {"name": "محمد علي", "phone": "+201234567890"}
  ]
}
```

**Backend changes needed**:
- `Config` dataclass: add `emergency_contacts: list[dict] = field(default_factory=list)`
- `GsmAlarm.send_alert()`: iterate over contacts list, send SMS + call to each
- API: contacts managed through existing `/api/settings` PUT endpoint

### 3. إعدادات الكشف (Detection Settings)

Row-style settings (label left, value right):
- حد EAR (ear_threshold)
- إطارات النعاس (ear_consec_frames)
- إطارات النوم المجهري (ear_microsleep_frames)
- حد MAR (mar_threshold)
- حد التثاؤب (yawn_count_threshold)

Tap a row to edit (inline input).

### 4. معايرة EAR (EAR Calibration)

Blue-bordered card:
- Description text
- Large EAR value display (accent color)
- Progress bar
- "بدء المعايرة" button
- Same calibration logic as current (5-second sampling, trim outliers, set 70% threshold)

### 5. إعدادات المنبه (Alarm Settings)

- فترة التهدئة (alarm_cooldown_seconds)
- مستوى الصوت (alarm_volume)

### 6. وحدة GSM (GSM Module)

- Connection status indicator (green dot = connected)
- Port display
- Baud rate display

### Save Button

- Full-width blue button "حفظ الإعدادات"
- Saves all settings via PUT `/api/settings`
- Toast confirmation

## Tab Bar

Fixed bottom navigation, 56px height:
- 4 tabs with SVG icons + Arabic labels
- Active tab highlighted in accent color (#00aaff)
- Tabs: مباشر, الجلسات, التحكم, الإعدادات

## API Changes

### Existing endpoints (no changes)

- `GET /api/stream` — MJPEG stream
- `GET /api/status` — current detection state
- `GET /api/settings` — read config
- `PUT /api/settings` — update config
- `GET /api/sessions` — session list
- `GET /api/sessions/<id>/events` — session events
- `GET /api/stats/daily` — daily stats
- `POST /api/control/alarm-test` — test alarm
- `POST /api/control/reset-counters` — reset counters

### Backend modifications

1. **`config.py`**: Add `emergency_contacts` field to Config dataclass (list of dicts with name/phone)
2. **`alarm/gsm_alarm.py`**: Modify `send_alert()` to iterate over emergency contacts list and send SMS + make call to each number
3. **`alarm/alarm_manager.py`**: Pass contacts from config to GSM alarm

## Technical Notes

- Single HTML file (`dashboard.html`) — no build system, no external dependencies
- CSS variables for theming
- Vanilla JavaScript (no frameworks)
- Status polling every 500ms via `fetch('/api/status')`
- Video stream via `<img src="/api/stream">` with auto-retry on error
- Web Audio API for browser-side alarm sounds
- All responsive, max-width 480px centered on larger screens
- Safe area padding for iOS notch/home indicator
